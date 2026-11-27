# Books Management Infrastructure

AWS infrastructure for the Sunrise Sprint project.

## Technology

- AWS CloudFormation
- AWS CLI
- GitHub Actions

## Infrastructure

| Template        | Responsibility       |
| --------------- | -------------------- |
| foundation.yaml | DynamoDB, SQS and S3 |

## Environment

- Region: ap-southeast-2
- Environment: Development

## Security

- Least privilege access
- Private S3 buckets
- Encryption at rest and in transit
- S3 object versioning
- Temporary AWS credentials

## Known limitations

S3 server access logging is deferred because the current
environment is intended for development and demonstration
using synthetic data.

## Validation

Run from the repository root:

    aws cloudformation validate-template \
        --template-body file://templates/foundation.yaml
