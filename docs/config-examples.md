# ALM: Azure DevOps pipelines

| Folder / file | Use |
|---|---|
| PowerPlatform-ALM-Template/ | Repository template for one project = one solution: `pipelines/` (capture, build, deploy, sync-dev, dependency-map, import template), `pipelines/config/` (solution.yml, targets.yml, source-values.yml), SETUP.md |
| PowerPlatform-ALM-Template/pipelines/export-settings.yml | Reads an environment's environment variable values and connections and writes them into the Library variable group for that environment |
| AppSet dependency pipeline/ | `azure-pipelines-appset-deps.yml` + `deps.ps1`: package or check the dependencies of a solution set (AppSet) before deployment |

Only `pipelines/config/*.yml` are edited per project:
```yaml
# pipelines/config/solution.yml
variables:
  solutionName: 'SolutionA'          # unique name in Dev
  dependencySources: ''              # e.g. 'SharedObjects=SharedObjects'
  workingBranch: 'develop'
  devConnection: 'pp-dev'    # Dev service connection

# pipelines/config/targets.yml
variables:
  defaultTarget: 'Dev-Deployment'
  checkerConnection: 'contoso-test'   # Solution Checker runs here
  flowOwners: ''   # 'contoso-prod=svc_pp_apps@contoso.com;...'
```
Upload the files into the project's repo (`pipelines` folder), create the pipelines from the YAML files, and set the
service connections, environment approvals and branch policy as described in the guide.
