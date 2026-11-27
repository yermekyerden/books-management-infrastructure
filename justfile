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
