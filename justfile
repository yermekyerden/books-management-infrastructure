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

# Validate infrastructure templates
validate:
    aws cloudformation validate-template --template-body file://templates/foundation.yaml
    aws cloudformation validate-template --template-body file://templates/compute.yaml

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
