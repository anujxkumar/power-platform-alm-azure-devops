# Power Platform ALM with Azure DevOps: one solution per project

> **Use this when:** makers build in a Dev environment and solutions must move to Test and Prod through **Azure DevOps** with capture → build → deploy, approvals on Prod, environment variables and connections set automatically, and dependent solutions handled before import.
> **Platforms:** Azure DevOps (Repos + Pipelines), Power Platform Build Tools, Power Platform service connections (service principal), Dataverse · **Effort:** ~10 min per new project once the template exists · **Risk:** Medium (deploys to Prod)

## Repository contents
| Path | What it is |
|---|---|
| [`docs/one-solution-per-project-template.md`](docs/one-solution-per-project-template.md) | How the standard template works: the two config files, creating the pipelines, permissions, Prod approval, how Deploy handles dependencies, environment variables and connections |
| [`docs/config-examples.md`](docs/config-examples.md) | `solution.yml` / `targets.yml` examples and the folder layout of the template |
| [`pipelines/azure-pipelines-solution-deps.yml`](pipelines/azure-pipelines-solution-deps.yml) | Pipeline that packages or checks the **dependencies of a set of solutions** before deployment (creates `_Deps` solutions in the source, optional settings files) |
| [`pipelines/deps.ps1`](pipelines/deps.ps1) | The dependency logic used by that pipeline |

The full template (capture / build / deploy / sync / export-settings YAML) lives in each project's repo; the docs here describe it so it can be rebuilt.

---

## 1. Overview & scope
~~~text
Dev (makers) ──Capture──► Git (PR into main) ──Build──► managed + unmanaged artifacts ──Deploy──► Test / Prod / Other
                                                                                          │ dependencies → pause → resume
                                                                                          │ environment variables → automatic
                                                                                          └ connections → pause → resume, flows on
~~~
**One project = one solution = one repo** using the same template. Only two files are edited per project.

## 2. Review / discovery
| Question | Why |
|---|---|
| How many solutions, and do they depend on each other or on shared/vendor solutions? | Dependency pipeline; vendor solutions list |
| Service principals per environment (application users with System Administrator) | Service connections |
| Who approves Prod? | Approvals on the Prod service connection |
| Environment variables that hold environment URLs | Deploy can replace the Dev address with the target's automatically |
| Connection owners in each environment (service accounts) | Flows are turned on with connections shared to the pipeline's app user |

## 3. Planning
| Decision | Choice |
|---|---|
| Branching | `develop` (capture) → PR → `main` (build) |
| Package type | Managed for Test/Prod (default), Unmanaged when needed |
| Approvals | Service connection *Approvals and checks* (no Azure DevOps Environments needed) |
| Dependencies | Checked on every deploy; missing ones brought from Git, another project's build, or exported from the source; vendor managed solutions from `dependencies/<UniqueName>/managed/` |

## 4. Deployment / configuration
Follow [docs/one-solution-per-project-template.md](docs/one-solution-per-project-template.md):
1. Upload the template to the project repo's `main` branch.
2. Edit `pipelines/config/solution.yml` and `targets.yml`.
3. Create the pipelines **Capture**, **Build**, **Deploy**, **Sync** from the YAML files.
4. Repo permissions for the build service (Contribute, Create branch, Contribute to PRs).
5. Allow the pipelines on each service connection; add approvers on Prod.

### Dependency check for a set of solutions
```yaml
# Run pipelines/azure-pipelines-solution-deps.yml with:
solutions: [ SharedObjects, AppA, AppB ]     # deployment order
packageType: Managed
applyChanges: false                          # dry run first
sourceConnection / sourceUrl / targetConnection / targetUrl
```

## 5. Validation & testing
- Capture produces a PR with only the expected component changes.
- Build artifacts: managed + unmanaged zips, solution checker results.
- Deploy to Test: dependencies resolved, environment variables correct (check one URL variable), flows on.

## 6. Rollback
Redeploy the previous build's managed artifact (keep at least the last N builds). For Prod, use a **holding solution / upgrade** strategy rather than deleting managed solutions.

## 7. Findings & lessons
1. Most failed deployments were **missing dependencies** (shared tables, vendor solutions) or **connections** that didn't exist in the target. Making Deploy pause with a clear list, then resume, removed most support calls.
2. Environment variables that hold the Dev address should be replaced **automatically**; manual values get forgotten.
3. Keep vendor (third-party managed) solutions out of your own export; list them with versions and install them separately.
4. One template for every project: makers learn it once.
