# Power Platform ALM with Azure DevOps: one solution per project

> **Use this when:** makers build in a Dev environment and solutions must move to Test and Prod through **Azure DevOps** with capture → build → deploy, approvals on Prod, environment variables and connections set automatically, and dependent solutions handled before import.
> **Platforms:** Azure DevOps (Repos + Pipelines), Power Platform Build Tools, Power Platform service connections (service principal), Dataverse · **Effort:** ~1 day for the first project (service principals, connections), ~10 min per new project afterwards · **Risk:** Medium (deploys to Prod)

> [!NOTE]
> **In plain words:** Apps are built in a test area and then need to move safely to live use. This guide automates that journey with Azure DevOps: save the app's latest version, package it, check it and deploy it to Test and then Production with an approval step, filling in each environment's settings automatically.
>
> **Who it helps:** Teams building Power Apps and flows who want safe, repeatable releases.  
> **What you end up with:** One-click, approved releases from Dev to Test to Prod.  
> **Real-world size:** About a day for the first project, then about 10 minutes for each new one.

**At a glance**

```mermaid
flowchart LR
  DEV["Dev environment<br/>makers"] --> EX["Export solution<br/>to repo"]
  EX --> B["Build pipeline<br/>managed solution"]
  B --> T["Test environment"]
  T -- "approval" --> P["Prod environment"]
```

## Contents
- [Repository files](#repository-files)
- [1. Overview & scope](#1-overview--scope)
- [2. Review / discovery](#2-review--discovery)
- [3. Planning](#3-planning)
- [4. Deployment, step by step](#4-deployment-step-by-step)
- [5. Running the pipelines](#5-running-the-pipelines)
- [6. Dependency check for a set of solutions](#6-dependency-check-for-a-set-of-solutions)
- [7. Validation & testing](#7-validation--testing)
- [8. Rollback](#8-rollback)
- [9. Findings & exceptions](#9-findings--exceptions)
- [10. Lessons learned](#10-lessons-learned)
- [References](#references)

## Repository files
| Path | What it is | Used in |
|---|---|---|
| [`docs/one-solution-per-project-template.md`](docs/one-solution-per-project-template.md) | How the standard template works: the two config files, creating the pipelines, permissions, Prod approval, how Deploy handles dependencies, environment variables and connections | [Section 4](#4-deployment-step-by-step) |
| [`docs/config-examples.md`](docs/config-examples.md) | `solution.yml` / `targets.yml` examples and the template's folder layout | [Step 5](#step-5--edit-the-two-config-files) |
| [`pipelines/azure-pipelines-solution-deps.yml`](pipelines/azure-pipelines-solution-deps.yml) | Pipeline that packages or checks the **dependencies of a set of solutions** before deployment (creates `_Deps` solutions in the source, optional settings files) | [Section 6](#6-dependency-check-for-a-set-of-solutions) |
| [`pipelines/deps.ps1`](pipelines/deps.ps1) | The dependency logic used by that pipeline | [Section 6](#6-dependency-check-for-a-set-of-solutions) |

The full template (capture / build / deploy / sync / export-settings YAML) lives in each project's repo; the docs here describe it so it can be rebuilt.

---

## 1. Overview & scope
~~~text
Dev (makers) ──Capture──► Git (PR into main) ──Build──► managed + unmanaged artifacts ──Deploy──► Test / Prod / Other
                                                                                          │ dependencies → pause → resume
                                                                                          │ environment variables → automatic
                                                                                          └ connections → pause → resume, flows on
~~~
**One project = one solution = one repo**, all using the same template. Only two files are edited per project.

| Pipeline | YAML in the template | What it does |
|---|---|---|
| **Capture** | `pipelines/capture.yml` | Exports the solution from Dev, unpacks it, commits to `develop`, opens a PR into `main`, refreshes the environment-variable boxes in `deploy.yml` |
| **Build** | `pipelines/build.yml` | Runs on merge to `main`: packs managed + unmanaged zips, runs Solution Checker, publishes artifacts |
| **Deploy** | `pipelines/deploy.yml` | Imports to Test / Prod / Other with dependencies, environment variables and connections handled |
| **Sync** (optional) | `pipelines/sync-dev.yml` | Brings another Dev in line with `main` |

## 2. Review / discovery
| Question | Why |
|---|---|
| How many solutions, and do they depend on each other or on shared/vendor solutions? | Decides the dependency handling and the vendor solution list |
| Is there a service principal (app registration) per environment, added as an **application user** with System Administrator? | Needed for the service connections |
| Who approves Prod? | Approvals on the Prod service connection |
| Environment variables that hold environment URLs | Deploy can replace the Dev address with the target's automatically |
| Connection owners in each environment (service accounts) | Flows are turned on with connections shared to the pipeline's app user |

## 3. Planning
| Decision | Choice |
|---|---|
| Branching | `develop` (Capture) → PR → `main` (Build) |
| Package type | **Managed** for Test/Prod (default); Unmanaged only when needed |
| Approvals | Service connection *Approvals and checks* (no Azure DevOps Environments needed) |
| Dependencies | Checked on every deploy; missing ones come from Git, another project's build, or an export from the source. Vendor managed solutions come from `dependencies/<UniqueName>/managed/` |
| Flow owners | One service account per environment owns the flows and their connections |

---

## 4. Deployment, step by step

### Step 1 – Service principal and application users (once per environment)
1. Entra admin center → **App registrations → New registration** (single tenant), for example `spn-pp-deploy`. Create a client secret or certificate.
2. Power Platform admin center → each environment → **Settings → Users + permissions → Application users → + New app user** → add the app → role **System Administrator**.

### Step 2 – Install Power Platform Build Tools
Azure DevOps → Organization settings → **Extensions** → install *Power Platform Build Tools* from the Visual Studio Marketplace.

### Step 3 – Service connections
Project settings → **Service connections → New → Power Platform**, one per environment (for example `pp-dev`, `contoso-test`, `contoso-prod`):
- Server URL: `https://<org>.crm.dynamics.com/`
- Tenant ID, Application (client) ID, client secret from Step 1.

### Step 4 – Create the project repo from the template
Upload the template folder to the repo's `main` branch (`pipelines/`, `pipelines/config/`, `dependencies/`, `SETUP.md`). Create a `develop` branch from `main`.

### Step 5 – Edit the two config files
These are the only files you edit per project (examples in [`docs/config-examples.md`](docs/config-examples.md)):
```yaml
# pipelines/config/solution.yml
variables:
  solutionName: 'SolutionA'          # unique name in Dev
  dependencySources: ''              # e.g. 'SharedObjects=SharedObjects'
  workingBranch: 'develop'
  devConnection: 'pp-dev'            # service connection of the SOURCE environment

# pipelines/config/targets.yml
variables:
  test_serviceConnection:  'contoso-test'
  prod_serviceConnection:  'contoso-prod'
  other_serviceConnection: ''
  checkerConnection: 'contoso-test'  # Solution Checker runs here
  flowOwners: ''                     # 'contoso-prod=svc_pp_apps@contoso.com;...'
```

### Step 6 – Create the pipelines
Pipelines → **New pipeline → Azure Repos Git →** this repo **→ Existing YAML**, and name them:

| YAML | Name |
|---|---|
| `pipelines/capture.yml` | **Capture** |
| `pipelines/build.yml` | **Build** |
| `pipelines/deploy.yml` | **Deploy** |
| `pipelines/sync-dev.yml` | **Sync** (optional) |

### Step 7 – Repo permissions for the build service
Project settings → Repositories → the repo → **Security** → *"<project> Build Service"*: **Contribute**, **Create branch**, **Contribute to pull requests** = Allow.

### Step 8 – Allow the pipelines on each service connection
Open each service connection → **Security** → allow these pipelines (or *Grant access to all pipelines*). The first run may also ask once to **Permit** them. No Azure DevOps *Environments* are needed.

### Step 9 – Prod approval
Prod service connection → **Approvals and checks → Approvals** → add the approvers.

### Step 10 – Connections in each target
In each target environment, create the connections the solution's connection references need (owned by the flow-owner service account) and **share** them with the pipeline's application user.

---

## 5. Running the pipelines
1. **Capture** → enter a commit message → complete the pull request into `main`.
2. **Build** runs by itself on the merge.
3. **Deploy** → choose:
   - *Deploy to*: Test / Prod / Other (for *Other*, type the service connection and environment URL on the Run panel)
   - *Package type*: Managed (default) or Unmanaged
   - environment variables: a variable holding the Dev address → **Target environment URL (Dev address replaced automatically)** or **Keep the value already in the target**; any other variable → type a value, or leave blank to keep the target's value (first deploy: the Dev value)

Deploy then, by itself:
1. **Dependencies:** checks the target. Missing solutions it can bring → the run **pauses** and lists them; **Resume** imports them first, then this solution. Something it can't bring (for example a managed third-party solution) → it **stops** before importing anything and says what is missing and why.
2. **Environment variables:** set automatically as above. Canvas-app links get the target app's ID.
3. **Connections:** uses connections shared with the pipeline's app user (the flow owner's first). Missing → **pauses** with *"create X, share with <app>"*; **Resume** connects them and turns the flows on.

**Third-party (managed) solutions:** Capture lists them in `pipelines/config/vendor-solutions.json` with their version. Put their managed zip in `dependencies/<UniqueName>/managed/` (Build adds it, Deploy installs it when missing), set a `source` (`github:owner/repo` or an https link), or install them in each target yourself.

**Other directions** (for example their environment → yours): set `devConnection` to the source and `test_serviceConnection` (or `other_…`) to the target. Nothing else changes.

## 6. Dependency check for a set of solutions
Use [`azure-pipelines-solution-deps.yml`](pipelines/azure-pipelines-solution-deps.yml) (logic in [`deps.ps1`](pipelines/deps.ps1)) before moving a **group** of related solutions to a new environment.
1. Create a pipeline from the YAML (Existing YAML), named for example **Solution dependencies**.
2. Run it with a **dry run** first:

   | Parameter | Example | Meaning |
   |---|---|---|
   | `solutions` | `[ SharedObjects, AppA, AppB ]` | Solutions in deployment order |
   | `packageType` | `Managed` | Managed or Unmanaged |
   | `applyChanges` | `false` | `false` = report only; `true` = create and fill `_Deps` solutions in the source |
   | `generateSettings` | `true` | Create settings templates for connection references and environment variables |
   | `useSettingsFiles` | `false` | Import with settings files from the repo `settings` folder |
   | `sourceConnection` / `sourceUrl` | `spn-pp-deploy` / `https://contoso-dev.crm.dynamics.com/` | Source environment |
   | `targetConnection` / `targetUrl` | `contoso-test` / `https://contoso-test.crm.dynamics.com` | Target environment |
3. Read the report: components missing in the target, grouped by solution.
4. Run again with `applyChanges: true` to create the `_Deps` solutions, then deploy them before the solutions themselves.

---

## 7. Validation & testing
| # | Test | Expected |
|---|---|---|
| 1 | Capture after a small change in Dev | A PR with only the expected component changes |
| 2 | Build | Managed + unmanaged zips and Solution Checker results in the artifacts |
| 3 | Deploy to Test | Dependencies resolved, one URL environment variable shows the **Test** address, flows on |
| 4 | Deploy to Prod | Waits for approval; imports the same build artifact that went to Test |
| 5 | Remove a connection in Test and redeploy | Run pauses with "create X, share with <app>" |

## 8. Rollback
Redeploy the **previous build's** managed artifact (keep at least the last few builds). For Prod, use the **upgrade** import (holding solution) rather than deleting managed solutions, which also deletes their data.

## 9. Findings & exceptions
| # | Finding | Handling |
|---|---|---|
| F1 | Most failed deployments were **missing dependencies** (shared tables, vendor solutions) | Deploy checks first and pauses with a clear list |
| F2 | Connections that didn't exist in the target | Deploy pauses with what to create and who to share it with |
| F3 | Environment variables kept the Dev URL after deployment | Dev address replaced automatically |
| F4 | Vendor managed solutions ended up in our exports | Listed separately in `vendor-solutions.json` with versions |

## 10. Lessons learned
1. Make Deploy **pause with a clear list, then resume**: it removed most support calls.
2. Replace environment variables that hold the Dev address **automatically**; manual values get forgotten.
3. Keep vendor (third-party managed) solutions out of your own export; install them separately.
4. One template for every project: makers learn it once.

---

## Symptoms and error messages this guide helps with

If you searched for one of these, you're in the right place:

- **Power Platform ALM with Azure DevOps pipelines**: Export, build and import stages.
- **Solution import fails with missing dependencies**: Dependency checks.
- **Connection references and environment variables in deployment pipelines**: Deployment settings files.
- **Power Platform Build Tools service connection setup**: Service principal setup.

## References
**Power Platform ALM**
- [Overview of ALM with Microsoft Power Platform](https://learn.microsoft.com/power-platform/alm/overview-alm)
- [Microsoft Power Platform Build Tools for Azure DevOps](https://learn.microsoft.com/power-platform/alm/devops-build-tools)
- [Build tool tasks reference](https://learn.microsoft.com/power-platform/alm/devops-build-tool-tasks)
- [Solution concepts (managed vs unmanaged)](https://learn.microsoft.com/power-platform/alm/solution-concepts-alm)
- [Upgrade or update a solution](https://learn.microsoft.com/power-apps/maker/data-platform/update-solutions)
- [Pre-populate connection references and environment variables (settings files)](https://learn.microsoft.com/power-platform/alm/conn-ref-env-variables-build-tools)
- [Environment variables overview](https://learn.microsoft.com/power-apps/maker/data-platform/environmentvariables)
- [Use Solution Checker](https://learn.microsoft.com/power-apps/maker/data-platform/use-powerapps-checker)

**Azure DevOps and identity**
- [Manage service connections](https://learn.microsoft.com/azure/devops/pipelines/library/service-endpoints)
- [Approvals and checks](https://learn.microsoft.com/azure/devops/pipelines/process/approvals)
- [Create a pipeline from existing YAML](https://learn.microsoft.com/azure/devops/pipelines/create-first-pipeline)
- [Manage application users in the Power Platform admin center](https://learn.microsoft.com/power-platform/admin/manage-application-users)
