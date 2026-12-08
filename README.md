# End-to-End DevSecOps Pipeline on Azure

**An automated, zero-trust DevSecOps reference architecture for deploying a Node.js workload and Azure infrastructure using GitHub Actions, OpenID Connect (OIDC) federation, shift-left security scanning, centralized vulnerability management (DefectDojo and Semgrep), and risk-tiered drift detection and remediation.**

![Terraform](https://img.shields.io/badge/IaC-Terraform-7B42BC?logo=terraform&logoColor=white)
![Azure](https://img.shields.io/badge/Cloud-Microsoft%20Azure-0078D4?logo=microsoftazure&logoColor=white)
![GitHub Actions](https://img.shields.io/badge/CI%2FCD-GitHub%20Actions-2088FF?logo=githubactions&logoColor=white)
![Docker](https://img.shields.io/badge/Containers-Docker-2496ED?logo=docker&logoColor=white)
![Node.js](https://img.shields.io/badge/App-Node.js-339933?logo=nodedotjs&logoColor=white)
![Auth](https://img.shields.io/badge/Auth-OIDC%20(no%20secrets)-success)
![SAST](https://img.shields.io/badge/SAST-Semgrep%20%7C%20njsscan-1B2A3D)
![SCA](https://img.shields.io/badge/SCA-Retire.js%20%7C%20CycloneDX%20SBOM-F7DF1E?logoColor=black)
![Secrets](https://img.shields.io/badge/Secrets-Gitleaks-2C3E50)
![Supply chain](https://img.shields.io/badge/Supply%20Chain-SHA--pinned%20actions%20%26%20images-success)
![IaC Scan](https://img.shields.io/badge/IaC%20Scan-Checkov-5C2D91)
![Container Scan](https://img.shields.io/badge/Container%20Scan-Trivy-1904DA?logo=trivy&logoColor=white)
![DAST](https://img.shields.io/badge/DAST-OWASP%20ZAP-00549E?logo=zap&logoColor=white)
![Hooks](https://img.shields.io/badge/Hooks-pre--commit-FAB040?logo=precommit&logoColor=black)
![Alerts](https://img.shields.io/badge/Alerts-Slack-4A154B)

---

## Architecture

![Architecture](docs/architecture.svg)


## Project Overview

**This project demonstrates how to build a production-grade DevSecOps delivery and governance pipeline where security controls are embedded across the entire software and infrastructure lifecycle—from local commits to pull requests, container builds, cloud deployments, and daily runtime operations.**

**Rather than treating security as a manual checklist at the end of a release, the pipeline enforces:**

- **Keyless, least-privilege authentication: Uses GitHub Actions OIDC federated credentials to authenticate to Azure with purpose-built custom RBAC roles (DevSecOps Plan Reader for read-only planning/drift checks; DevSecOps CICD Role plus ABAC-constrained RBAC delegation scoped to deployment/remediation environments) without long-lived client secrets or broad built-in roles like Contributor or Owner.**

- **Shift-left & continuous scanning: Combines pre-commit secret scanning (gitleaks), pull-request SAST/SCA/SBOM/secrets checks (Semgrep, njsscan, Retire.js, CycloneDX, Gitleaks), IaC policy checks (Checkov), container image scanning (Trivy), and daily dynamic application security testing (OWASP ZAP baseline). Gitleaks also guards the infrastructure pipeline.**

- **Centralized vulnerability tracking: Programmatically ingests findings from every scanner (SAST, SCA, secrets, IaC, container and DAST) into DefectDojo, with optional Semgrep platform integration. njsscan results also appear in the GitHub Security tab, and Terraform plans appear as pull-request comments.**

- **Safe, risk-tiered drift remediation: Runs daily drift detection (terraform plan -detailed-exitcode) and automatically remediates non-destructive drift while gating destructive changes (delete or replace) behind Slack alerts and manual approval on the production GitHub environment.**

- **Pinned, immutable supply chain: Every GitHub Action is pinned to a full commit SHA and the Docker base image to a `sha256` digest, never a mutable tag such as `v2` or `latest`, so a hijacked tag cannot slip malicious code into pipelines that hold cloud credentials.**


## The problem

Security usually breaks down in delivery pipelines in predictable ways:

1. **Security arrives late.** Scans run (if at all) after the code is written, so fixes are expensive and get postponed.
2. **Findings are scattered.** Every tool reports in its own format and place. Nobody has one view of risk, so nothing gets triaged or tracked over time.
3. **Pipelines hold the keys to production.** Long-lived cloud secrets stored in CI are a leading cause of breaches. Even without secrets, a pipeline identity with `Contributor` or `Owner` on a subscription means one compromised workflow can reach everything in it.
4. **Cloud infrastructure drifts.** Someone changes a setting in the portal, and the real environment quietly stops matching the reviewed code.
5. **Automation is either too timid or too dangerous.** Teams either fix nothing automatically, or run auto-remediation that can delete production resources without anyone noticing.

## The solution

The project treats the pipeline as a layered set of controls, each catching what the previous layer can miss, with every scanner feeding one place:

```
 Developer     Pull request                Release                      Runtime
 ─────────     ────────────                ───────                      ───────
 Gitleaks  →   SAST (Semgrep, njsscan)     Trivy image gate (blocks) →  Daily OWASP ZAP scan
 pre-commit    SCA + SBOM (Retire.js)      Plan review + approval       Daily drift detection
 hook          Secrets (Gitleaks)          Saved-plan apply             Auto / gated remediation
               IaC scan (Checkov)                                       Slack alert if a delete waits
                       │                           │                            │
                       └───────────────────────────┼────────────────────────────┘
                                                   ▼
                           DefectDojo: findings from every scanner
                           (plus Semgrep platform and the GitHub Security tab)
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
│   ├── infra-scan.yaml         # IaC + secrets scan -> DefectDojo, plan on PR, gated apply on main
│   ├── build-and-push.yaml     # Test, build, Trivy scan -> DefectDojo, push to ACR, deploy to ACI
│   └── sec-cron-jobs.yaml      # Daily DAST -> DefectDojo, drift detection and remediation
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

- **Checkov** scans the Terraform and imports its JSON report into **DefectDojo** (a `Checkov Scan` test). Findings are advisory (`soft_fail`).
- **Gitleaks** also scans here. A secret finding fails the scan job, which blocks the plan and the deploy.
- **`terraform plan`** runs with the read-only identity. On pull requests the plan is posted (and updated in place) as a PR comment.
- On `main`, the plan is saved as an artifact, and the **deploy** job applies *that exact plan* after a reviewer approves the `production` environment.

### 3. Application pipeline (`build-and-push.yaml`)
Runs on changes under `app/`.

- Tests run first. The image is built from a **digest-pinned base image**, tagged with the commit SHA, and scanned with **Trivy**.
- Trivy's JSON report is imported into **DefectDojo** (a `Trivy Scan` test), whether or not the scan passes.
- Fixable `CRITICAL` or `HIGH` vulnerabilities **fail the build before the image reaches the registry**.
- The image is deployed to **Azure Container Instances**, which pulls from ACR with a **user-assigned managed identity**, so no registry passwords exist.

### 4. Daily security jobs (`sec-cron-jobs.yaml`)
Runs daily at 03:00 UTC.

- **OWASP ZAP baseline scan** (DAST) against the running application. The report is imported into **DefectDojo** (a `ZAP Scan` test), so DAST findings are triaged in the same place as everything else.
- **Drift detection** with `terraform plan -detailed-exitcode` using the read-only identity. A single de-duplicated GitHub issue tracks drift, updates each day and closes itself when the drift is gone.
- **Remediation** is risk-tiered (see the decision flow above).

### 5. Pre-commit hook
Gitleaks scans staged changes and blocks a commit that contains a secret, before it enters git history.

## Security coverage

| Stage | Control | Tool | Behaviour |
|---|---|---|---|
| Commit | Secrets | Gitleaks (pre-commit) | Blocks the commit |
| Pull request | SAST | Semgrep, njsscan | Advisory: reported to DefectDojo (njsscan also in the Security tab) |
| Pull request | SCA and SBOM | Retire.js, CycloneDX | Advisory: reported to DefectDojo |
| Pull request | Secrets | Gitleaks action | Advisory in the code scan, reported to DefectDojo. **Blocks** the infrastructure pipeline |
| Pull request | IaC misconfiguration | Checkov | Advisory (`soft_fail`): reported to DefectDojo |
| Build | Supply chain | SHA-pinned actions and base image | Immutable references: a moved tag cannot change what runs |
| Release | Container vulnerabilities | Trivy | **Blocks** the push on fixable CRITICAL/HIGH, results reported to DefectDojo |
| Release | Infrastructure change control | Plan review plus environment approval | **Blocks** the apply until approved |
| Runtime | DAST | OWASP ZAP | Daily, reported to DefectDojo |
| Runtime | Configuration drift | `terraform plan` | Daily, auto-fix or gated fix |

## Design decisions

### Identity and access

**No stored cloud credentials (OIDC).** GitHub Actions authenticates to Azure with short-lived OIDC tokens through workload identity federation. There are no client secrets to leak, rotate or expire.

**Two identities, not one.** The *plan* identity is read-only. The *deploy* identity can change infrastructure. A pull request can only ever obtain the plan identity, so a malicious or buggy workflow change cannot modify Azure.

**Custom roles instead of `Contributor` and `Reader`.** A pipeline identity with `Contributor` on the subscription can modify or delete almost anything in it, and a compromised workflow inherits that blast radius. Both identities use purpose-built roles instead:

- The **deploy role** grants full control over only the resource providers this project manages, plus policy management. It excludes role assignments, role definitions and locks.
- The **plan role** covers the same resource providers, restricted to `/*/read`, plus the two list actions Terraform needs to refresh an App Service. Keeping both roles on the same provider list means a resource the pipeline can deploy is also one it can plan.

**Delegated role assignments with an ABAC condition.** The workload needs to create role assignments (for example, `AcrPull` for the container identity), which normally means a powerful role such as `Owner`. Instead, the deploy identity gets *Role Based Access Control Administrator* with a condition:

- it can **create or delete** assignments only for a fixed list of pre-approved runtime roles (Storage Blob Data Contributor and AcrPull)
- it can assign them only to **service principals**, never to users or groups
- it cannot assign `Owner`, `Contributor`, or itself any elevated role

The allowed role IDs are written out in the condition, with the role names beside them in a comment. Check them against Azure before applying (`az role definition list --name AcrPull --query "[0].name" -o tsv`), because a wrong GUID would silently allow the wrong role.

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

**Central vulnerability management.** Every scanner reports into **DefectDojo**: the code scans, Checkov, Trivy and ZAP all import their results, so findings from different tools share one triage workflow, deduplication and history. Semgrep also reports to its own platform where the organisation uses it.

**Two engagements, by purpose.** Pull-request scans (code and infrastructure) report to a `GitHub CI` engagement, and post-merge scans (Trivy and ZAP) report to a `GitHub CD` engagement, so findings stay separated by when they were found. Scans of a whole target (Trivy, ZAP) set `close_old_findings`, so a fixed finding closes by itself. Pull-request scans leave it off, so results from one branch cannot close findings reported from another.

**Normalised artifacts.** The code-scan jobs copy their output into one folder with fixed filenames before uploading. That removes the path-mismatch failures that otherwise cause silent "missing file" gaps.

**Enforcement where it is cheap and accurate, advice elsewhere.** Gates are placed where false positives are low or the cost of a miss is high (secrets at commit and in the infrastructure pipeline, fixable critical image CVEs, infrastructure changes). Noisier SAST, SCA and IaC checks are advisory by default, so developers keep moving while findings still land in a tracked backlog. Making any scan blocking is a one-line change.

**Local checks are a convenience, CI is the control.** The pre-commit hook gives fast feedback, but `--no-verify` can skip it, so the same class of scan also runs in CI.

### Supply chain integrity

**Everything the pipeline runs is pinned to an immutable reference.** Every third-party GitHub Action is referenced by its full 40-character commit SHA, and the Docker base image by its `sha256` digest. None uses a mutable tag such as `v2` or `latest`. The readable version stays beside the pin as a comment:

```yaml
- uses: actions/checkout@de0fac2e4500dabe0009e67214ff5f5447ce83dd # v6.0.2
```

```dockerfile
FROM <base-image>:<tag>@sha256:<64-character-digest>
```

**Why it matters here.** A tag is a pointer its owner can move at any time. If a maintainer account is compromised, an attacker can repoint `@v2` to malicious code, and every workflow that references it runs that code on its next trigger. These jobs are worth attacking: they run with `id-token: write` to mint Azure tokens, and they handle the DefectDojo token and Slack webhook. A SHA or digest is content-addressed, so the code that was reviewed is the code that runs, builds are reproducible, and any dependency change appears as a visible diff in a pull request.

**Pins and scanning work together.** A digest freezes *which* image is used, not whether that image is vulnerable. Trivy scans the built image on every run against the current vulnerability database, so a newly disclosed CVE in the pinned base image still fails the gate. The image is built once, tagged with the commit SHA and pushed only after the scan passes, so what Trivy scanned is exactly what gets deployed.

**Trade-off.** Pins do not update themselves, and that stops silent attacks and silent security patches alike. Enable Dependabot for the `github-actions` and `docker` ecosystems so that bumps arrive as reviewed pull requests. Check each new SHA against the project's release tag, and make sure it belongs to the action's own repository, because a commit from a fork can be referenced through the upstream repository's URL. GitHub also offers a policy under **Settings, Actions, General** that rejects actions not pinned to a full-length commit SHA. Check that it is available for your repository or organisation, and turn it on so an unpinned reference fails the run instead of relying on a reviewer noticing it.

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
- A reachable [DefectDojo](https://github.com/DefectDojo/django-DefectDojo) instance, a Semgrep account (optional), and a Slack workspace with an *incoming webhook URL* configured.

> **DefectDojo must be reachable from GitHub-hosted runners.** `localhost` will not work. Use a hosted instance, a private network, a self-hosted runner or a tunnel for testing. For this, we will use Docker Desktop locally, and use `cloudflared` to get a unique URL.

Clone DefectDojo from its Github repo (or download the ZIP file to save time, because of the size of the repo.)
```bash
 git clone https://github.com/DefectDojo/django-DefectDojo.git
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
git clone https://github.com/Be4rCl4w/End-to-end-DevSecOps-Deployment.git
cd End-to-end-DevSecOps-Deployment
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

Add these secrets at the level shown in the *Where* column: repository-level under **Settings → Secrets and variables → Actions**, or environment-level under **Settings → Environments → `<environment>`**.

| Secret | Value | Needed by | Where |
|---|---|---|---|
| `AZURE_TENANT_ID` | Entra tenant ID | All Azure jobs | Repository |
| `AZURE_SUBSCRIPTION_ID` | Subscription ID | All Azure jobs | Repository |
| `AZURE_PLAN_CLIENT_ID` | Plan identity app ID | Plan and drift detection | Repository |
| `AZURE_CLIENT_ID` | Deploy identity app ID | Apply, app deploy, remediation | `production` and `production-auto` |
| `ACR_NAME` and `ACR_LOGIN_SERVER` | Registry name / `<name>.azurecr.io` | App pipeline (set in Step 6) | `production` and `production-auto` |
| `ACI_MANAGED_IDENTITY_ID` | Full resource ID of the container identity | App pipeline (set in Step 6) | `production` and `production-auto` |
| `DEFECTDOJO_URL` and `DEFECTDOJO_TOKEN` | Instance URL (no trailing slash) and API v2 key | All four pipelines | Repository |
| `PRODUCT_TYPE` | Name of an existing DefectDojo product type | All four pipelines | Repository |
| `SEMGREP_APP_TOKEN` | Semgrep token (optional) | Code scan pipeline | Repository |
| `SLACK_WEBHOOK_URL` | Incoming webhook URL | Drift pipeline | Repository |

Repository **variable**: `IMAGE_NAME` (for example `my-app`), set in both `production` and `production-auto`.

Repository-level secrets are also readable by jobs that run inside an environment, so the app pipeline's build job (which runs in `production-auto`) can use the DefectDojo secrets.


### Step 5: Prepare DefectDojo and Slack

- **DefectDojo:** To get `DEFECTDOJO_URL`, install `cloudflared` by running `choco install cloudflared`. After the installation, run `cloudflared tunnel --url http://localhost:8080 --http-host-header localhost:8080`. This will create a unique URL. Copy it and use it as `DEFECTDOJO_URL`. Make sure you have set up DefectDojo and it is running as described in **Prerequisites**. Generate its API key. The pipelines import with these scan types: `Semgrep JSON Report`, `Retire.js Scan`, `CycloneDX Scan`, `SARIF`, `Checkov Scan`, `Trivy Scan` and `ZAP Scan`. Create the product type named in `PRODUCT_TYPE`; the pipelines then create the product and the `GitHub CI` and `GitHub CD` engagements automatically (`auto_create_context`), as long as the API user is allowed to add products to that product type. Free tunnel URLs change on every restart, so update `DEFECTDOJO_URL` each time.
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

<img width="1920" height="1080" alt="Screenshot (4)" src="https://github.com/user-attachments/assets/4280cd93-b1d8-43e9-b3de-a0ef19a0c4b6" />


## Verifying it works

| To see | Do this |
|---|---|
| Secret blocked at commit | Stage a file containing a fake token-shaped string and commit |
| SAST/SCA findings | Open a PR touching `app/`, then check the run and DefectDojo |
| IaC findings and plan comment | Open a PR touching `workload/`, then check the PR comment and the `Checkov Scan` test in DefectDojo |
| Image gate and findings | Add a dependency with a known fixable critical CVE and watch the Trivy step fail. The `Trivy Scan` test in DefectDojo should show the finding |
| DAST findings | After the next scheduled run (03:00 UTC), check the `ZAP Scan` test in the `GitHub CD` engagement |
| Auto-remediation | Change a managed setting (for example turn web app networking to public) in the Azure portal, then run the drift workflow and watch it self-heal |
| Approval path and Slack alert | Merge a PR that removes a resource and leave the deploy pending, so the next drift run reports a delete and alerts Slack |
| Role condition working | Try adding a role assignment for a non-delegable role (for example `Contributor`) in Terraform, and confirm the apply is rejected |

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `AuthorizationFailed` on a resource type | Its resource provider is not in the deploy or plan role | Add the provider to both role definitions and re-apply the bootstrap |
| A role assignment is rejected during apply | The role's GUID is not in the condition, or `principal_type` is missing | Add the GUID to the condition or set `principal_type = "ServicePrincipal"` |
| Plan fails to read an App Service | The plan role lacks the web config list actions | Check the two `Microsoft.Web/sites/...list/action` entries in the plan role |
| `AADSTS70021: No matching federated identity record` | OIDC subject does not match | Compare the subject in the error with the credentials in Entra ID |
| Fails right after the bootstrap apply | Role propagation delay | Wait a few minutes and re-run |
| DefectDojo import returns `400` about `scan_type` | The name does not match the instance's parser name | List valid names at `GET /api/v2/test_types/` and copy the one you need exactly |
| `Product ... does not exist and no product_type_name provided` | `PRODUCT_TYPE` is empty or the secret is not visible to that job | Set `PRODUCT_TYPE` at repository level |
| Infra or app job fails at the DefectDojo import | DefectDojo or the tunnel is down, or the tunnel URL changed | Restart the tunnel, update `DEFECTDOJO_URL` and re-run |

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
- **Findings upload sits on the delivery path.** The infra and app pipelines import their reports before planning or pushing, so an unreachable DefectDojo (for example a stopped `cloudflared` tunnel) can fail those jobs. Mark the import steps `continue-on-error` if reporting must never block a release.
- **Pins need upkeep.** Actions and the base image are pinned to SHAs and digests. That stops a moved tag from changing what runs, but upstream fixes only arrive when someone bumps the pin. Dependabot (`github-actions` and `docker` ecosystems) opens those bumps as reviewable pull requests.

## Cleanup

Resources here cost money (App Service plan, container registry and the container group).

```bash
az group delete --name "DevSecOps-RG" --yes 
terraform destroy       #this removes the state backend, CI identities and custom roles
```

## What this project demonstrates

- Designing a multi-stage **DevSecOps** pipeline across SAST, SCA, secrets, IaC, container and DAST testing
- **Zero-secret cloud authentication** with scoped federated identities and environment-based access control
- **Least-privilege Azure RBAC:** custom roles, a read-only plan role derived from the deploy role, and ABAC-conditioned role delegation instead of broad built-in roles
- Safe **Infrastructure as Code** delivery: plan review, saved-plan apply, state hardening and concurrency control
- **Risk-based automation**: automatic where it is safe, human-approved where it is destructive
- **Vulnerability management** at scale: every scanner (SAST, SCA, secrets, IaC, container and DAST) feeds one DefectDojo product through SARIF, SBOM and native report formats
- Practical troubleshooting of real CI/CD, Azure RBAC and OIDC issues, documented as design decisions
- **Software supply chain hygiene:** every third-party action and the container base image is pinned to an immutable SHA or digest, so a hijacked tag cannot inject code into a pipeline that holds cloud credentials
