# Checks

Read-only call allowlist and per-phase checks. Every check names the call it uses. A check with no call available is a coverage gap, not a finding.

## Call allowlist (boto3 / aws-mcp `aws___run_script`)

Read verb prefixes only: `describe_`, `get_`, `list_`, `head_`, `lookup_`, `batch_get_`, `search_`, `simulate_` (dry-run). Deny prefixes (`create_`, `delete_`, `put_`, `update_`, `attach_`, `detach_`, `associate_`, `disassociate_`, `modify_`, `run_`, `start_`, `stop_`, `terminate_`, `invoke_`, `publish_`, `tag_`, `untag_`, `enable_`, `disable_`, `assume_`, `generate_`) are hard stops — see `guard-scan.cjs`.

## Phase 1 — Identity and boundaries

| Check | Call |
|---|---|
| Which principal and account am I | `sts.get_caller_identity()` |
| Account belongs to expected org/OU | `organizations.describe_organization()`, `..._account()` |
| SCPs that actually restrict this account | `organizations.list_policies_for_target()` |
| Whether an identity is bounded | `iam.get_user()`, `..., list_attached_user_policies()`, `list_role_policies()` — look for `PermissionsBoundary` absence |

## Phase 2 — IAM posture

- Root account has no active access key; MFA enabled. `iam.get_account_summary()`, `list_users()`, `list_virtual_mfa_devices()`
- Console users without MFA: `iam.list_users()` → `list_mfa_devices(UserName=…)`
- Wildcards: `iam.list_policies(Scope='Local')` → `get_policy_version()`; flag `Action:"*"` with `Resource:"*"`, and `iam:*`/`*:*` on human identities
- Privilege escalation paths: `iam.list_attached_role_policies()` / `inline` → flag `iam:CreatePolicyVersion`, `iam:PassRole`+`ec2:RunInstances`, `iam:AttachRolePolicy`, `iam:UpdateAssumeRolePolicy`, `sts:AssumeRole` on `*`
- Stale credentials: `iam.list_access_keys()` — age and `LastUsed` from `get_access_key_last_used()`, never the secret
- Trust-policy wildcards: `iam.get_role()` → `AssumeRolePolicyDocument` with `Principal:"*"` and no `Condition`
- Cross-account trust without `ExternalId`: `iam.list_roles()` → filter `aws:ExternalId` absence

## Phase 3 — Network and storage exposure

- SG ingress to `0.0.0.0/0` / `::/0`: `ec2.describe_security_groups()`; flag 22/3389 always, plus any port with `IpRanges` and no SG reference
- Public S3: `s3.list_buckets()`, `s3.get_bucket_policy_status()`, `get_public_access_block()`, `get_bucket_acl()` — flag missing block + policy `Principal:"*"`
- Public RDS/Redshift/OpenSearch: `rds.describe_db_instances()` (`PubliclyAccessible`), `redshift.describe_clusters()`, `opensearch.describe_domains()` (access policy)
- Public snapshots/AMIs: `ec2.describe_snapshots(OwnerIds=['self'])` → `create_volume_permissions`, `describe_images(Owners=['self'])` → `Public`
- Load balancers internet-facing with no auth: `elbv2.describe_load_balancers()` (`Scheme`)

## Phase 4 — Detection and logging gaps

- `cloudtrail.describe_trails(includeShadowTrails=True)` — multi-region, `LogFileValidationEnabled`, logging status via `get_trail_status()`
- `config.describe_configuration_recorders()`, `..._delivery_channels()`
- `guardduty.list_detectors()`, `securityhub.get_enabled_standards()`, `accessanalyzer.list_analyzers()`
- Flow logs: `ec2.describe_flow_logs()` — VPCs and subnets with none
- Alarm coverage on root use / IAM changes / CloudTrail disable: `cloudwatch.describe_alarms()`

## Phase 5 — Encryption and secrets

- Unencrypted volumes/snapshots/RDS/queues/topics: `ec2.describe_volumes()` (`Encrypted`), `rds.describe_db_instances()` (`StorageEncrypted`), `sqs.get_queue_attributes()` (`KmsMasterKeyId`), `sns.get_topic_attributes()`
- KMS key policy allowing `Principal:"*"` or cross-account without condition: `kms.list_keys()` → `describe_key()`, `get_key_policy()`
- Secrets in launch config/user-data: `ec2.describe_launch_template_versions()` — flag `UserData` only if it contains a credential-looking literal; never record the value
- Parameter Store/Secrets Manager metadata only: `ssm.describe_parameters()`, `secretsmanager.list_secrets()` — never `get_parameter(WithDecryption=True)` / `get_secret_value()`

## Phase 6 — Compute and runtime

- Instance profile broader than workload: `ec2.describe_instances()` → `IamInstanceProfile` → `iam.list_attached_role_policies()`
- Public Lambda URLs / function policies: `lambda.list_functions()`, `get_policy()` with `Principal:"*"` and no source restriction
- IMDSv1 permitted: `ec2.describe_instances()` → `MetadataOptions.HttpTokens == 'optional'`
- ECS/EKS node role breadth: `eks.describe_cluster()`, `ecs.describe_task_definition()` for privileged/host-network containers

## Phase 7 — Third-party trust

- Cross-account roles whose trust omits both `ExternalId` and a source condition — `iam.list_roles()` + `get_role()`
- OIDC providers with wildcard `sub` / `aud`: `iam.list_open_id_connect_providers()`, `get_open_id_connect_provider()`
- Resource policies granting `Principal:"*"`: `s3.get_bucket_policy()`, `sqs.get_queue_attributes(AttributeNames=['Policy'])`, `sns`, `ecr`, `secretsmanager.get_resource_policy()`, `kms`

## Severity handoff

Use the `security-advisor` outcome classes — do not invent a scale: a reachable exposure is `exposure-only`; an observed probe that was refused is `attempted-blocked`; a control-plane change is `control-plane-change`; anything that cannot be evidenced is `indeterminate`.
