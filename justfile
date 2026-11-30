export AWS_PROFILE := env_var_or_default("AWS_PROFILE", "sunrise-sprint")
export AWS_REGION := env_var_or_default("AWS_REGION", "ap-southeast-2")
export AWS_PAGER := ""

default:
    @just --list

# Authenticate with AWS
login:
    aws login

# Verify authentication
auth:
    aws sts get-caller-identity

# Validate all CloudFormation templates
validate:
    #!/usr/bin/env bash
    set -euo pipefail

    for template in templates/*.yaml; do
        echo "Validating $template"
        aws cloudformation validate-template \
            --template-body "file://$template" >/dev/null
    done

# List infrastructure stacks
stacks:
    aws cloudformation describe-stacks --query 'Stacks[].{Name:StackName,Status:StackStatus}' --output table

# Inspect stack resources
resources stack:
    aws cloudformation describe-stack-resources --stack-name "sunrise-sprint-{{ stack }}" --query 'StackResources[].{Resource:LogicalResourceId,Status:ResourceStatus}' --output table

# Retrieve stack outputs
outputs stack:
    aws cloudformation describe-stacks --stack-name "sunrise-sprint-{{ stack }}" --query 'Stacks[0].Outputs' --output table

# Check Systems Manager connectivity
instances:
    aws ssm describe-instance-information --query 'InstanceInformationList[].{Status:PingStatus,OS:PlatformName}' --output table

# Start the API EC2 instance
ec2-start: (_ec2-power "start")

# Stop the API EC2 instance
ec2-stop: (_ec2-power "stop")

# Manage the EC2 instance with explicit confirmation
_ec2-power action:
    #!/usr/bin/env bash
    set -euo pipefail

    action="{{ action }}"

    case "$action" in
        start) target_state="running" ;;
        stop) target_state="stopped" ;;
        *)
            echo "Unsupported action: $action"
            exit 1
            ;;
    esac

    instance_id=$(aws cloudformation describe-stacks \
        --stack-name sunrise-sprint-compute \
        --query "Stacks[0].Outputs[?OutputKey=='ApiInstanceId'].OutputValue | [0]" \
        --output text)

    if [[ ! "$instance_id" =~ ^i-[0-9a-f]+$ ]]; then
        echo "Invalid EC2 instance ID."
        exit 1
    fi

    echo "AWS profile: $AWS_PROFILE"
    echo "AWS region:  $AWS_REGION"
    echo "Instance:    $instance_id"
    echo "Action:      $action"

    read -r -p "Are you sure? [y/N] " confirmation

    if [[ "$confirmation" != "y" && "$confirmation" != "Y" ]]; then
        echo "Operation cancelled."
        exit 0
    fi

    aws ec2 "${action}-instances" --instance-ids "$instance_id"

    aws ec2 wait "instance-${target_state}" --instance-ids "$instance_id"

    echo "EC2 instance is now $target_state."

# Retrieve the current API instance ID
instance-id:
    @aws cloudformation describe-stacks --stack-name sunrise-sprint-compute --query "Stacks[0].Outputs[?OutputKey=='ApiInstanceId'].OutputValue | [0]" --output text

# Open an interactive EC2 shell
shell:
    aws ssm start-session --target "$(just instance-id)"

# Forward the private API port to localhost
tunnel:
    aws ssm start-session --target "$(just instance-id)" --document-name AWS-StartPortForwardingSession --parameters '{"portNumber":["8080"],"localPortNumber":["18080"]}'

# Inspect both Lambda aliases and event source mappings
lambda-status:
    #!/usr/bin/env bash
    set -euo pipefail

    for component in audit publisher; do
        function="sunrise-sprint-$component"
        output_key="${component^}EventSourceMappingId"

        mapping_id=$(aws cloudformation describe-stacks \
            --stack-name "$function" \
            --query "Stacks[0].Outputs[?OutputKey=='$output_key'].OutputValue | [0]" \
            --output text)

        aws lambda get-alias \
            --function-name "$function" \
            --name live \
            --query '{Alias:AliasArn,Version:FunctionVersion}'

        mapping=$(aws lambda get-event-source-mapping \
            --uuid "$mapping_id")

        jq '{UUID,State,FunctionArn,LastProcessingResult}' <<< "$mapping"

        jq -e '
            .State == "Enabled" and
            (.FunctionArn | endswith(":live"))
        ' <<< "$mapping" >/dev/null
    done

# Inspect the audit queue and dead-letter queue
queues:
    #!/usr/bin/env bash
    set -euo pipefail

    for queue in sunrise-sprint-audit sunrise-sprint-audit-dlq; do
        echo "=== $queue ==="

        url=$(aws sqs get-queue-url \
            --queue-name "$queue" --query QueueUrl --output text)

        aws sqs get-queue-attributes \
            --queue-url "$url" \
            --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible
    done

# Inspect Lambda logs
logs component:
    aws logs tail "/aws/lambda/sunrise-sprint-{{ component }}" --since 15m

# Run the live API and audit smoke test
smoke:
    bash scripts/smoke-test.sh
