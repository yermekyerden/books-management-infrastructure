# Books Management Infrastructure

AWS infrastructure for Sunrise Sprint, provisioned using AWS CloudFormation and operated through AWS CLI, GitHub Actions and Just.

## Architecture

```mermaid
flowchart LR
    Client -->|SSM tunnel| EC2
    ECR -->|Docker image| EC2
    EC2 --> DynamoDB
    DynamoDB --> Streams[DynamoDB Streams]
    Streams --> Publisher[Publisher Lambda]
    Publisher --> SQS
    SQS --> Storage[Storage Lambda]
    Storage --> S3[Audit events bucket]
    SQS --> DLQ
    Publisher --> Failures[Failed records bucket]
```

## CloudFormation stacks

| Template                 | Responsibility                                        |
| ------------------------ | ----------------------------------------------------- |
| `foundation.yaml`        | DynamoDB, SQS, dead-letter queue and S3 buckets       |
| `compute.yaml`           | VPC, EC2, security group and instance role            |
| `identity.yaml`          | GitHub OIDC identity provider                         |
| `deployment.yaml`        | Audit CI/CD permissions                               |
| `api-delivery.yaml`      | ECR and API CI/CD permissions                         |
| `audit.yaml`             | Storage Lambda and SQS event source mapping           |
| `publisher.yaml`         | Publisher Lambda, stream mapping and failure handling |
| `infrastructure-ci.yaml` | Infrastructure CI/CD permissions                      |

## Environment

- Region: `ap-southeast-2`
- Default AWS profile: `sunrise-sprint`
- EC2: Amazon Linux 2023, x86-64, t3.small
- Lambda runtime: .NET 10

The EC2 AMI is explicitly pinned. Image upgrades require a deliberate infrastructure update and application redeployment.

## Provisioning and deployment

Provision the foundation and identity stacks first. Compute depends on the foundation table. Lambda stacks require uploaded deployment packages and foundation outputs. The publisher additionally requires the DynamoDB stream ARN.

Create the deployment IAM roles after their dependencies exist. Configure the corresponding GitHub repository variables with the stack outputs.

The infrastructure pipeline validates every template and deploys the foundation stack. Privileged infrastructure updates remain explicit operator operations.

The API pipeline builds an immutable Docker image, publishes it to ECR, discovers the current EC2 instance through CloudFormation and deploys through Systems Manager.

The audit pipeline uploads content-addressed ZIP packages, verifies checksums, publishes Lambda versions and promotes the `live` aliases.

## Lambda release ownership

CloudFormation owns function configuration, initial deployment packages and event source mappings. Audit CI/CD owns subsequent code releases and alias promotion.

Before updating a Lambda stack, reconcile its `LambdaArtifactKey` with the SHA-256 of the currently intended deployment package in S3. Preserve `UseLiveAlias=true` and the enabled publisher mapping.

Function configuration changes require publishing a new version and explicitly promoting it to the `live` alias. Coordinate infrastructure updates with application deployments to avoid concurrent changes.

## Operations

```bash
just login
just auth
just validate
just stacks
just resources compute
just outputs foundation
just instances
just ec2-start
just shell
just tunnel
just lambda-status
just queues
just logs publisher
just logs audit
just smoke
just ec2-stop
```

Run `just smoke` in a separate terminal while the SSM tunnel is open. It creates, updates and deletes a dedicated test book and verifies the resulting audit records.

## Security

- Temporary AWS credentials and GitHub OIDC.
- Resource-scoped IAM permissions and tag-restricted EC2 deployment.
- IMDSv2 and encrypted EBS volumes.
- No inbound EC2 security group rules.
- Private, encrypted and versioned S3 buckets.
- HTTPS enforcement for bucket access.
- Immutable ECR tags and image scanning.
- Required IAM wildcards are retained only where supported resource restrictions are unavailable or additional conditions provide the authorization boundary.

## Limitations

The environment is designed for development and demonstration. It does not provide high availability, public API authentication, automatic failure replay or guaranteed global audit ordering.

S3 access logging and operational alert notifications are deferred. SSM deployment permissions provide privileged access to matching EC2 instances.

Stop EC2 when not in use. Other AWS resources may continue to incur charges.
