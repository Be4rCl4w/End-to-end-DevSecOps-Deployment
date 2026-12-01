# End-to-End DevSecOps Pipeline on Azure

[![Code Scans](https://github.com/Be4rCl4w/End-to-end-DevSecOps-Deployment/actions/workflows/custom-code-scan.yaml/badge.svg)](https://github.com/Be4rCl4w/End-to-end-DevSecOps-Deployment/actions/workflows/custom-code-scan.yaml)
[![Infra Pipeline](https://github.com/Be4rCl4w/End-to-end-DevSecOps-Deployment/actions/workflows/infra-scan.yaml/badge.svg)](https://github.com/Be4rCl4w/End-to-end-DevSecOps-Deployment/actions/workflows/infra-scan.yaml)
[![App Pipeline](https://github.com/Be4rCl4w/End-to-end-DevSecOps-Deployment/actions/workflows/build-and-push.yaml/badge.svg)](https://github.com/Be4rCl4w/End-to-end-DevSecOps-Deployment/actions/workflows/build-and-push.yaml)
[![Daily Security Jobs](https://github.com/Be4rCl4w/End-to-end-DevSecOps-Deployment/actions/workflows/sec-cron-jobs.yaml/badge.svg)](https://github.com/Be4rCl4w/End-to-end-DevSecOps-Deployment/actions/workflows/sec-cron-jobs.yaml)

**An automated, zero-trust DevSecOps reference architecture for deploying a Node.js workload and Azure infrastructure using GitHub Actions, OpenID Connect (OIDC) federation, shift-left security scanning, centralized vulnerability management (DefectDojo and Semgrep), and risk-tiered drift detection and remediation.**


## Project Overview

**This project demonstrates how to build a production-grade DevSecOps delivery and governance pipeline where security controls are embedded across the entire software and infrastructure lifecycle—from local commits to pull requests, container builds, cloud deployments, and daily runtime operations.**

**Rather than treating security as a manual checklist at the end of a release, the pipeline enforces:**

- **Keyless, least-privilege authentication: Uses GitHub Actions OIDC federated credentials to authenticate to Azure with purpose-built custom RBAC roles (DevSecOps Plan Reader for read-only planning/drift checks; DevSecOps CICD Role plus ABAC-constrained RBAC delegation scoped to deployment/remediation environments) without long-lived client secrets or broad built-in roles like Contributor or Owner.**

- **Shift-left & continuous scanning: Combines pre-commit secret scanning (gitleaks), pull-request SAST/SCA/SBOM/secrets checks (Semgrep, njsscan, Retire.js, CycloneDX, Gitleaks), IaC policy checks (Checkov), container image scanning (Trivy), and daily dynamic application security testing (OWASP ZAP baseline).**

- **Centralized vulnerability tracking: Programmatically ingests multi-scanner findings into DefectDojo (with optional Semgrep platform integration) and surfaces SARIF/PR feedback directly in GitHub.**

- **Safe, risk-tiered drift remediation: Runs daily drift detection (terraform plan -detailed-exitcode) and automatically remediates non-destructive drift while gating destructive changes (delete or replace) behind Slack alerts and manual approval on the production GitHub environment.**


## The problem

Security usually breaks down in delivery pipelines in predictable ways:

1. **Security arrives late.** Scans run (if at all) after the code is written, so fixes are expensive and get postponed.
2. **Findings are scattered.** Every tool reports in its own format and place. Nobody has one view of risk, so nothing gets triaged or tracked over time.
3. **Pipelines hold the keys to production.** Long-lived cloud secrets stored in CI are a leading cause of breaches. Even without secrets, a pipeline identity with `Contributor` or `Owner` on a subscription means one compromised workflow can reach everything in it.
4. **Cloud infrastructure drifts.** Someone changes a setting in the portal, and the real environment quietly stops matching the reviewed code.
5. **Automation is either too timid or too dangerous.** Teams either fix nothing automatically, or run auto-remediation that can delete production resources without anyone noticing.

## The solution

The project treats the pipeline as a layered set of controls, each catching what the previous layer can miss:

```
 Developer      Pull request             Release                    Runtime
 ─────────      ────────────             ───────                    ───────
 Gitleaks   →   SAST (Semgrep, njsscan)  Trivy image gate       →   Daily OWASP ZAP scan
 pre-commit     SCA + SBOM (Retire.js)    Plan review + approval     Daily drift detection
                Secrets (Gitleaks)        Saved-plan apply           Auto / gated remediation
                IaC scan (Checkov)                                   Slack alerts
                          ↓
                 DefectDojo · Semgrep platform · GitHub Security tab
```

### Architecture

```mermaid
flowchart LR
    Dev["Developer"] -->|commit| PC["pre-commit: Gitleaks"]
    PC -->|push or PR| GH["GitHub Actions"]

    GH --> CS["Code scan pipeline: Semgrep, njsscan, Retire.js, Gitleaks"]
    GH --> IP["Infra pipeline: Checkov, plan, gated apply"]
    GH --> AP["App pipeline: test, build, Trivy gate, push, deploy"]

    CS --> DD[("DefectDojo")]
    CS --> SG["Semgrep platform (optional)"]
    CS --> SEC["GitHub Security tab"]
    IP --> SEC

    IP -->|"OIDC"| AZ["Azure"]
    AP -->|"OIDC"| AZ
    CRON["Daily jobs: ZAP + drift detection"] -->|"OIDC, read-only"| AZ
    CRON -->|"delete in plan"| SL["Slack alert"]
    CRON -->|"no deletes"| REM["Auto-remediate"]
    REM -->|"OIDC, deploy identity"| AZ
```

### Drift remediation decision flow

```mermaid
flowchart TD
    A["Daily terraform plan -detailed-exitcode"] --> B{"Exit code"}
    B -->|0| C["No drift: close the drift issue"]
    B -->|1| D["Plan error: fail the job"]
    B -->|2| E["Drift: open or update a GitHub issue"]
    E --> F{"Does the plan delete or replace anything?"}
    F -->|No| G["production-auto environment: apply immediately"]
    F -->|Yes| H["Slack alert + production environment: wait for a reviewer"]
    G --> I["Re-plan to verify no drift, close the issue"]
    H --> I
```

## What is in the repository

```
.
├── .github/workflows/
│   ├── custom-code-scan.yaml   # SAST, SCA, secrets scans -> DefectDojo
│   ├── infra-scan.yaml         # IaC scan, plan on PR, gated apply on main
│   ├── build-and-push.yaml     # Test, build, scan image, push to ACR, deploy to ACI
│   └── sec-cron-jobs.yaml      # Daily DAST + drift detection and remediation
├── app/                        # Node.js application and Dockerfile
├── workload/                   # Terraform for the application infrastructure (infra.tf)
├── bootstrap.tf                # One-time Terraform: state backend, CI identities, custom roles
└── .pre-commit-config.yaml     # Gitleaks pre-commit hook
```

## The pipelines

### 1. Code scanning (`custom-code-scan.yaml`)
Runs on pull requests that touch `app/`, and on demand.

- **Semgrep** (JS, Node.js and secrets rule packs) runs in two modes: `semgrep ci` reports to the Semgrep platform when `SEMGREP_APP_TOKEN` is set, and `semgrep scan` writes a JSON report for DefectDojo.
- **njsscan** adds Node.js-specific SAST and uploads SARIF to GitHub Code Scanning.
- **Retire.js** finds vulnerable JavaScript dependencies and generates a **CycloneDX SBOM**.
- **Gitleaks** scans for committed secrets.
- Every report is normalised into one `scan-results/` folder and passed as artifacts to a final job that imports each report into **DefectDojo** through its REST API, with the right scan type and a separate test title per SARIF tool.

### 2. Infrastructure pipeline (`infra-scan.yaml`)
Runs on changes under `workload/`.

- **Checkov** scans the Terraform and uploads SARIF to the Security tab.
- **`terraform plan`** runs with the read-only identity. On pull requests the plan is posted (and updated in place) as a PR comment.
- On `main`, the plan is saved as an artifact, and the **deploy** job applies *that exact plan* after a reviewer approves the `production` environment.

### 3. Application pipeline (`build-and-push.yaml`)
Runs on changes under `app/`.

- Tests run first. The image is built, tagged with the commit SHA, and scanned with **Trivy**.
- Fixable `CRITICAL` or `HIGH` vulnerabilities **fail the build before the image reaches the registry**.
- The image is deployed to **Azure Container Instances**, which pulls from ACR with a **user-assigned managed identity**, so no registry passwords exist.

### 4. Daily security jobs (`sec-cron-jobs.yaml`)
Runs daily at 03:00 UTC.

- **OWASP ZAP baseline scan** (DAST) against the running application. Findings are raised as GitHub issues.
- **Drift detection** with `terraform plan -detailed-exitcode` using the read-only identity. A single de-duplicated GitHub issue tracks drift, updates each day and closes itself when the drift is gone.
- **Remediation** is risk-tiered (see the decision flow above).

### 5. Pre-commit hook
Gitleaks scans staged changes and blocks a commit that contains a secret, before it enters git history.

## Security coverage

| Stage | Control | Tool | Behaviour |
|---|---|---|---|
| Commit | Secrets | Gitleaks (pre-commit) | Blocks the commit |
| Pull request | SAST | Semgrep, njsscan | Advisory: reported to DefectDojo and the Security tab |
| Pull request | SCA and SBOM | Retire.js, CycloneDX | Advisory: reported to DefectDojo |
| Pull request | Secrets | Gitleaks action | Advisory: reported to DefectDojo |
| Pull request | IaC misconfiguration | Checkov | Advisory (`soft_fail`): SARIF in the Security tab |
| Release | Container vulnerabilities | Trivy | **Blocks** the push on fixable CRITICAL/HIGH |
| Release | Infrastructure change control | Plan review plus environment approval | **Blocks** the apply until approved |
| Runtime | DAST | OWASP ZAP | Daily, raises an issue |
| Runtime | Configuration drift | `terraform plan` | Daily, auto-fix or gated fix |

## Design decisions

### Identity and access

**No stored cloud credentials (OIDC).** GitHub Actions authenticates to Azure with short-lived OIDC tokens through workload identity federation. There are no client secrets to leak, rotate or expire.

**Two identities, not one.** The *plan* identity is read-only. The *deploy* identity can change infrastructure. A pull request can only ever obtain the plan identity, so a malicious or buggy workflow change cannot modify Azure.

**Custom roles instead of `Contributor` and `Reader`.** A pipeline identity with `Contributor` on the subscription can modify or delete almost anything in it, and a compromised workflow inherits that blast radius. Both identities use purpose-built roles instead:

- The **deploy role** grants full control over only the resource providers this project manages, plus policy management. It excludes role assignments, role definitions and locks.
- The **plan role** is built from the *same* provider list, restricted to `/*/read`, plus the two list actions Terraform needs to refresh an App Service. Both roles read from one list in Terraform, so they cannot drift apart.

**Delegated role assignments with an ABAC condition.** The workload needs to create role assignments (for example, `AcrPull` for the container identity), which normally means a powerful role such as `Owner`. Instead, the deploy identity gets *Role Based Access Control Administrator* with a condition:

- it can **create or delete** assignments only for a fixed list of pre-approved runtime roles (Storage Blob Data Contributor and AcrPull)
- it can assign them only to **service principals**, never to users or groups
- it cannot assign `Owner`, `Contributor`, or itself any elevated role

The allowed role IDs are looked up by name from Azure instead of hand-typed, so a mistyped GUID cannot silently allow the wrong role.

| Identity | Trusted OIDC subjects | Azure roles | Used for |
|---|---|---|---|
| Plan | `pull_request`, `ref:refs/heads/main` | Custom *Plan Reader* (subscription), Storage Blob Data Contributor (state account) | PR plans, push plans, drift detection |
| Deploy | `environment:production`, `environment:production-auto` | Custom *CICD* role (subscription), conditioned RBAC Administrator (subscription), Storage Blob Data Contributor (state account) | Infra apply, app deploy, remediation |

**Federated credentials are bound to GitHub environments.** The deploy identity is only issued to jobs that run in a protected environment, so the approval gate *is* the access control.

**Least privilege in CI.** Infrastructure workflows set `permissions: {}` at the top and grant each job only what it needs.

**Bootstrap is separate from the workload.** The state storage, the CI identities and the custom roles live in their own Terraform module, with their own state, applied once by a human. The pipeline never manages its own credentials or permissions.

### Terraform workflow

**Plan and apply are separated, and the reviewed plan is the applied plan.** The saved `tfplan` is uploaded as an artifact and applied unchanged. Terraform refuses a saved plan if the state moved after it was created, so a stale approval fails safely.

**Plan artifacts expire fast.** Plans can contain sensitive values, so retention is short.

**One concurrency group (`terraform-prod`)** is shared by the deploy and remediation jobs, so two applies can never run against the same state at once.

**Hardened remote state.** The backend is an Azure Storage account with shared-key access disabled (Entra ID auth only), TLS 1.2 minimum, no public blobs and blob versioning for recovery.

### Drift detection and remediation

**Drift is detected with exit codes.** `-detailed-exitcode` distinguishes no drift (0), a failed plan (1) and drift (2), so a broken plan is never mistaken for a clean one.

**Deletions are detected from the plan's JSON, not by grepping for the word "delete".** The pipeline checks whether any resource change's `actions` array contains `delete`. That also catches *replacements* (`delete` and `create`), which destroy a resource, and it avoids false positives from resource names or tags.

**Approval is enforced by environment selection.** The remediation job picks its GitHub environment at runtime:
- no deletes uses `production-auto`, which has no reviewers, so it applies immediately
- deletes uses `production`, which has required reviewers, so it waits

**The team is alerted in Slack** when a delete is waiting, with a link to the run and a list of the affected resources.

**Self-verifying and self-cleaning.** After remediation the job re-plans to confirm no drift remains, and then closes the tracking issue. Raw plan output is kept out of public issues, because it can expose resource metadata.

### Scanning and findings management

**Layered, complementary tools.** Each class of problem is covered by a tool built for it, rather than one tool trying to cover everything.

**Central vulnerability management.** Every report is imported into **DefectDojo**, so findings from different tools share one triage workflow, deduplication and history. Semgrep also reports to its own platform where the organisation uses it.

**Normalised artifacts.** Each scan job copies its output into one folder with fixed filenames before uploading. That removes the path-mismatch failures that otherwise cause silent "missing file" gaps.

**Enforcement where it is cheap and accurate, advice elsewhere.** Gates are placed where false positives are low or the cost of a miss is high (secrets at commit, fixable critical image CVEs, infrastructure changes). Noisier SAST, SCA and IaC checks are advisory by default, so developers keep moving while findings still land in a tracked backlog. Making any scan blocking is a one-line change.

**Local checks are a convenience, CI is the control.** The pre-commit hook gives fast feedback, but `--no-verify` can skip it, so the same class of scan also runs in CI.

### Secure-by-default infrastructure

The Terraform in `workload/` is written to pass the scans the pipeline runs:
- Container registry: admin user disabled, anonymous pull disabled
- Key Vault: RBAC authorisation, public network access disabled
- Storage: shared keys disabled, OAuth by default, no public blobs, TLS 1.2, versioning
- App Service: HTTPS only, TLS 1.2, FTPS disabled, publishing basic-auth disabled, public access disabled, VNet integration, health check, managed identity
- Container pulls use a user-assigned managed identity with `AcrPull`
- Network: VNet with subnets built through `for_each` and a `dynamic` delegation block

## Prerequisites

- An Azure subscription where you can create resources, custom role definitions and role assignments (for example `Owner`), plus permission to create Entra ID app registrations
- A GitHub repository (private or public) and admin rights to create environments and secrets
- Locally: Azure CLI, Terraform 1.5 or later (the pipelines pin 1.11.4), Git, Python 3.9+ and [Gitleaks](https://github.com/gitleaks/gitleaks)
- A reachable [DefectDojo](https://github.com/DefectDojo/django-DefectDojo) instance, a Semgrep account (optional), and a Slack workspace with  *incoming webhook URL* configured.

> **DefectDojo must be reachable from GitHub-hosted runners.** `localhost` will not work. Use a hosted instance, a private network, a self-hosted runner or a tunnel for testing. For this, we will use Docker Desktop locally, and use `cloudflared` to get a unique URL.

Clone DefectDojo from its Github repo (or download the ZIP file to save time, because of the size of the repo.)
```bash
 git clone `https://github.com/DefectDojo/django-DefectDojo.git`
 cd django-DefectDojo
 docker compose up
```

After the initialization of DefectDojo, run the command below to obtain the password you will use to login the UI. Username is `admin`
```bash
docker compose logs initializer | grep "Admin password:"   #For Linux
docker compose logs initializer | Select-String "Admin password" #For Windows
```

> To access the Web Interface, open your browser and navigate to http://localhost:8080


## Deployment guide

### Step 1: Configure the bootstrap module

In `bootstrap.tf`, set the variables for your repository and make the storage account name globally unique:

```hcl
github_org       = "<your-github-org-or-username>"   # no suffixes, exactly as in the GitHub URL
github_repo      = "<your-repo-name>"
environment_name = "production"
```

These values form the OIDC subject (`repo:<org@...>/<repo@...>:...`), so any typo means Azure rejects the login. (From repo setting, go to action => OIDC => "*Default subject claim prefix*")


### Step 2: Apply the bootstrap (once, from your machine)

The account you use must be able to create role definitions and conditioned role assignments (for example `Owner`).

```bash
az login
git clone https://github.com/Be4rCl4w/End-to-end-DevSecOps-Deploymen.git
terraform init
terraform plan
terraform apply
```

This creates the state storage account and container, two Entra ID app registrations with federated credentials, the custom roles and their assignments. Collect the IDs you need:

```bash
az account show --query "{tenant:tenantId, subscription:id}" -o table
az ad app list --display-name "gh-<repo>-terraform-plan"   --query "[0].appId" -o tsv   # AZURE_PLAN_CLIENT_ID
az ad app list --display-name "gh-<repo>-terraform-deploy" --query "[0].appId" -o tsv   # AZURE_CLIENT_ID
```

New role assignments and definitions can take a few minutes to propagate. If the first workflow run gets an authorisation error, wait and re-run.

### Step 3: Create the GitHub environments

In **Settings → Environments**:

| Environment | Required reviewers | Deployment branches |
|---|---|---|
| `production` | **Yes** (your approvers) | `main` only |
| `production-auto` | No | `main` only |

### Step 4: Add secrets and variables

In **Settings → Secrets and variables → Actions**, as **repository-level** secrets (some jobs run outside an environment):

| Secret | Value | Needed by | Where: repo/production-auto/production
|---|---|---|---|
| `AZURE_TENANT_ID` | Entra tenant ID | All Azure jobs | All |
| `AZURE_SUBSCRIPTION_ID` | Subscription ID | All Azure jobs | All |
| `AZURE_PLAN_CLIENT_ID` | Plan identity app ID | Plan and drift detection | Repo |
| `AZURE_CLIENT_ID` | Deploy identity app ID | Apply, app deploy, remediation | production and production-auto |
| `ACR_NAME` and `ACR_LOGIN_SERVER` | Registry name / `<name>.azurecr.io` | App pipeline (set in Step 8) | production and production-auto |
| `ACI_MANAGED_IDENTITY_ID` | Full resource ID of the container identity | App pipeline (set in Step 8) | production and production-auto |
| `DEFECTDOJO_URL` and `DEFECTDOJO_TOKEN` | Instance URL (no trailing slash) and API v2 key | Code scan pipeline | Repo |
| `PRODUCT_TYPE` | DefectDojo product type name | Code scan pipeline | Repo |
| `SEMGREP_APP_TOKEN` | Semgrep token (optional) | Code scan pipeline | Repo |
| `SLACK_WEBHOOK_URL` | Incoming webhook URL | Drift pipeline | Repo |

Repository **variable**: `IMAGE_NAME` (for example `my-app`). production and production-auto


### Step 5: Prepare DefectDojo and Slack

- **DefectDojo:** To get `DEFECTDOJO_URL`, install `cloudflared` by running `choco install cloudflared`. After the intallation, run ` cloudflared tunnel --url http://localhost:8080 --http-host-header localhost:8080`. This will create a unique URL. Copy it and use it as `DEFECTDOJO_URL`. Make sure you have set up DefectDojo and it is running as described in **Prerequisites**. Generate its API key. (the pipeline uses `Semgrep JSON Report`, `Retire.js Scan`, `CycloneDX Scan` and `SARIF`).
- **Slack:** create an app with Incoming Webhooks enabled, add a webhook to your alerts channel and store the URL as a secret.

### Step 6: Deploy in the right order

The app pipeline needs the registry and identity that the infrastructure pipeline creates, so run them in this order:

1. **Infrastructure:** run `infra-scan.yaml` on `main` (push a change under `workload/`, or use *Run workflow*). Approve the `production` deployment.
2. **Read back the outputs and set the remaining secrets:**
   ```bash
   az acr show -n <acr-name> --query loginServer -o tsv                         # ACR_LOGIN_SERVER
   az identity show -g DevSecOps-RG -n ACI-identity --query id -o tsv          # ACI_MANAGED_IDENTITY_ID
   ```
3. **Application:** run `build-and-push.yaml`. After it passes tests, the Trivy gate and approval, the app is live on ACI.
4. **Daily jobs:** run `sec-cron-jobs.yaml` manually from `main` (*Run workflow*). Drift detection runs on dispatch, and the ZAP scan runs on the schedule.

### Step 7: Install the pre-commit hook (every developer, once per clone)

```bash
pip install pre-commit
# install Gitleaks (for example: winget install gitleaks.gitleaks, or brew install gitleaks)
pre-commit install
```

## Verifying it works

| To see | Do this |
|---|---|
| Secret blocked at commit | Stage a file containing a fake token-shaped string and commit |
| SAST/SCA findings | Open a PR touching `app/`, then check the run and DefectDojo |
| IaC findings and plan comment | Open a PR touching `workload/`, then check the Security tab and PR comment |
| Image gate | Add a dependency with a known fixable critical CVE and watch the Trivy step fail |
| Auto-remediation | Change a managed setting (for example a tag) in the Azure portal, then run the drift workflow and watch it self-heal |
| Approval path and Slack alert | Merge a PR that removes a resource and leave the deploy pending, so the next drift run reports a delete and alerts Slack |
| Role condition working | Try adding a role assignment for a non-delegable role (for example `Contributor`) in Terraform, and confirm the apply is rejected |

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `AuthorizationFailed` on a resource type | Its resource provider is not in `cicd_providers` | Add the provider and re-apply the bootstrap |
| A role assignment is rejected during apply | The role is not in `delegable_roles`, or `principal_type` is missing | Add the role to the list or set `principal_type = "ServicePrincipal"` |
| Plan fails to read an App Service | The plan role lacks the web config list actions | Check the two `Microsoft.Web/sites/...list/action` entries in the plan role |
| `AADSTS70021: No matching federated identity record` | OIDC subject does not match | Compare the subject in the error with the credentials in Entra ID |
| Fails right after the bootstrap apply | Role propagation delay | Wait a few minutes and re-run |

## Design trade-offs and limitations

Every design choice has a cost, so here are the known ones:

- **Most scans are advisory.** This favours developer flow over strict gating. Teams with stricter requirements can make individual scans blocking.
- **Custom roles need maintenance.** A new resource type in a new provider fails with a 403 until you add the provider to the shared list. The failure is explicit and the fix is a one-line change.
- **The deploy identity is still subscription-scoped.** It is far narrower than `Contributor`, but it can manage the listed providers anywhere in the subscription. Scoping to resource groups would require creating the groups in the bootstrap module.
- **Residual privilege-escalation paths** to be aware of:
  - `Microsoft.ManagedIdentity/*` lets it attach any user-assigned identity to resources it creates.
  - Policy write permissions can weaken guardrails.
  Each can be narrowed further by scoping the roles to resource groups and by moving policy management to a separate pipeline.
- **The plan identity can read App Service configuration,** including app settings. Keep secrets in Key Vault references, not in app settings.
- **Auto-remediation reverts manual changes.** Anything that is not a delete is applied without asking, including deliberate portal changes. Teams who want a stricter policy can extend the approval rule to updates.
- **The demo endpoint is public HTTP** so the DAST scan can reach it. A production setup would sit behind a WAF and TLS-terminating gateway.
- **DefectDojo must be reachable from the internet or a self-hosted runner.**
- **Hardening backlog:** some third-party actions in the app pipeline are referenced by version tag rather than commit SHA. The infrastructure and scanning workflows are mostly pinned.

## Cleanup

Resources here cost money (App Service plan, container registry and the container group).

```bash
az container delete -g DevSecOps-RG -n my-awesome-app --yes
cd workload  && terraform destroy       # needs the deploy identity or an admin login
cd ../bootstrap && terraform destroy    # last: this removes the state backend, CI identities and custom roles
```

## What this project demonstrates

- Designing a multi-stage **DevSecOps** pipeline across SAST, SCA, secrets, IaC, container and DAST testing
- **Zero-secret cloud authentication** with scoped federated identities and environment-based access control
- **Least-privilege Azure RBAC:** custom roles, a read-only plan role derived from the deploy role, and ABAC-conditioned role delegation instead of broad built-in roles
- Safe **Infrastructure as Code** delivery: plan review, saved-plan apply, state hardening and concurrency control
- **Risk-based automation**: automatic where it is safe, human-approved where it is destructive
- **Vulnerability management** at scale with DefectDojo, SARIF and SBOM standards
- Practical troubleshooting of real CI/CD, Azure RBAC and OIDC issues, documented as design decisions