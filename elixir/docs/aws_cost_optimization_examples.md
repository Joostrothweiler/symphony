# AWS Cost Optimization Examples

Symphony does not manage AWS spend directly, but teams commonly use it in repositories that own AWS
infrastructure. This guide gives you example content you can turn into tickets, runbooks, or docs
when you need a concrete starting point for cost estimation, budget alerts, and efficient default
configuration.

The examples below are intentionally illustrative rather than price quotes. AWS pricing changes by
region and usage pattern, so use the current AWS Pricing Calculator and Cost Explorer data before
you commit to a budget or rollout plan.

The YAML snippets are policy examples, not copy-paste AWS API payloads. Use them to define the
inputs, thresholds, and guardrails you want before you map them into Terraform, CloudFormation, or
console configuration.

## Cost Estimation Example

Start with the cost drivers you can measure before you discuss optimization:

| Component | Main driver | Example planning input | How to estimate |
| --- | --- | --- | --- |
| ECS/Fargate workers | task hours, vCPU, memory | `2` tasks, `0.25` vCPU, `0.5 GiB`, `310` hours/month | Model the steady-state and peak-month variants in AWS Pricing Calculator |
| RDS | instance hours, storage, backups | `db.t4g.micro`, `310` hours/month, `20 GiB` storage | Separate always-on databases from short-lived preview databases |
| EBS | provisioned GiB, snapshot retention | `60 GiB` `gp3`, `7` day snapshots | Track storage and backup retention as separate line items |
| CloudWatch Logs | ingest volume, retention days | `25 GiB`/month, `14` day retention | Estimate short retention for app logs and longer retention only for audit logs |

Example estimation worksheet:

```yaml
environment: staging
region: eu-west-1
services:
  ecs_fargate:
    tasks: 2
    vcpu_per_task: 0.25
    memory_gib_per_task: 0.5
    hours_per_month: 310
  rds:
    instance_class: db.t4g.micro
    hours_per_month: 310
    storage_gib: 20
  ebs:
    volume_type: gp3
    total_gib: 60
    snapshot_retention_days: 7
  cloudwatch_logs:
    ingest_gib_per_month: 25
    retention_days: 14
estimation_process:
  - Fill in regional pricing with AWS Pricing Calculator.
  - Import historical usage from Cost Explorer when the workload already exists.
  - Save one "steady-state" estimate and one "peak month" estimate.
  - Set the monthly budget from the higher-confidence baseline, not from the absolute peak.
```

Use the same worksheet every month so you can compare forecasted spend, actual spend, and the
change introduced by each optimization.

## Budget Alerts Example

Use AWS Budgets for monthly guardrails and combine actual and forecasted thresholds so you get
signal before a surprise invoice appears.

Example alert policy:

```yaml
budget:
  name: platform-staging-monthly
  limit_usd: 250
  scope:
    linked_accounts:
      - platform-staging
    tags:
      Environment: staging
      Owner: platform
  notifications:
    - threshold_percent: 50
      basis: ACTUAL
      delivery: email
      recipients:
        - finops@example.com
        - platform-oncall@example.com
    - threshold_percent: 80
      basis: FORECASTED
      delivery: sns
      topic_arn: arn:aws:sns:eu-west-1:123456789012:platform-cost-alerts
    - threshold_percent: 100
      basis: ACTUAL
      delivery: sns
      topic_arn: arn:aws:sns:eu-west-1:123456789012:platform-cost-alerts
response_playbook:
  50_percent_actual:
    - Confirm that the spend matches planned deploys.
    - Check for unexpectedly large log ingestion or idle instances.
  80_percent_forecasted:
    - Pause optional scale-outs in non-production.
    - Review Cost Optimization Hub and Cost Explorer recommendations.
  100_percent_actual:
    - Escalate to the owning team.
    - Require explicit approval before adding new always-on resources.
```

In practice, teams usually scope budgets by account, service, or cost-allocation tag. That keeps
alerts actionable and avoids mixing dev/test noise into production budgets.

## Sample Configurations For Efficient Defaults

Cost optimization is more reliable when the defaults are conservative instead of relying on manual
cleanup.

Example default profile:

```yaml
required_tags:
  - Environment
  - Owner
  - CostCenter

non_production:
  scheduler:
    weekdays_start: "07:00 Europe/Amsterdam"
    weekdays_stop: "19:00 Europe/Amsterdam"
    weekend_state: stopped
  compute:
    min_replicas: 0
    max_replicas: 2
    instance_preference:
      - burstable
      - arm64

storage:
  ebs:
    volume_type: gp3
    delete_on_termination: true
    snapshot_retention_days: 7
  cloudwatch_logs:
    application_retention_days: 14
    audit_retention_days: 30

review_cadence:
  weekly:
    - Check Cost Explorer for idle resources and anomalous spikes.
    - Review Cost Optimization Hub recommendations.
  monthly:
    - Revisit Savings Plans or Reserved Instance coverage for steady workloads.
    - Remove unused snapshots, load balancers, and elastic IPs.
```

Why these defaults help:

- Explicit tags make budgets, dashboards, and chargeback reports usable.
- Stop schedules keep dev and staging resources from running all night and through weekends.
- `gp3` is a strong default for general-purpose EBS volumes because AWS documents it as priced up
  to `20%` lower per GiB than `gp2` while providing predictable baseline performance.
- Short log retention prevents CloudWatch Logs from becoming a silent long-tail cost.
- A weekly review catches the small leaks that rarely trigger urgent alerts on their own.

## Suggested Rollout Order

1. Tag resources so budgets and reports can isolate each environment.
2. Build the first Pricing Calculator estimate for the top three cost drivers only.
3. Create one monthly budget per environment with `50%`, `80%`, and `100%` thresholds.
4. Apply stop schedules and retention limits to non-production resources.
5. Review Cost Explorer and Cost Optimization Hub weekly until spend stabilizes.

## Reference Docs

- [AWS Pricing Calculator](https://docs.aws.amazon.com/cost-management/latest/userguide/pricing-calculator.html)
- [AWS Cost Explorer](https://docs.aws.amazon.com/cost-management/latest/userguide/ce-what-is.html)
- [AWS Budgets](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-managing-costs.html)
- [AWS Budgets notifications and subscribers](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-sns-policy.html)
- [AWS Cost Optimization Hub](https://docs.aws.amazon.com/cost-management/latest/userguide/coh-what-is.html)
- [Amazon EBS `gp3` volumes](https://docs.aws.amazon.com/ebs/latest/userguide/general-purpose.html)
- [CloudWatch Logs retention](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/Working-with-log-groups-and-streams.html#SettingLogRetention)
