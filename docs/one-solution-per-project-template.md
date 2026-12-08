# Power Platform ALM pipelines - standard template (v11)

Full guide with screenshots: *Power Platform ALM - One Solution per Project (Setup & User Guide)*.

Use this same folder for every solution / project. **Edit only two files:**

| File | What to set |
|---|---|
| `pipelines/config/solution.yml` | `solutionName` (the solution's unique Name in the source environment), `devConnection` (service connection of the SOURCE environment), `devEnvironmentUrl` (optional) |
| `pipelines/config/targets.yml` | `test_serviceConnection` / `prod_serviceConnection` / `other_serviceConnection` (+ optional URL and flow owner each) |

Nothing else is edited by hand. Capture keeps `deploy.yml`'s environment-variable boxes up to date by itself.

## Set up a new project (10 minutes)
1. Upload this folder to the repo's `main` branch.
2. Edit `solution.yml` and `targets.yml`.
3. Pipelines -> New pipeline -> Azure Repos Git -> this repo -> Existing YAML, and name them:
   `pipelines/capture.yml` -> **Capture**, `pipelines/build.yml` -> **Build**, `pipelines/deploy.yml` -> **Deploy**,
   `pipelines/sync-dev.yml` -> **Sync** (optional).
4. Repo permissions: Project settings -> Repositories -> repo -> Security -> "<project> Build Service":
   Contribute, Create branch, Contribute to pull requests = Allow.
5. Service connections used in the two files: open each -> Security -> allow these pipelines (or "Grant access to all
   pipelines"). The first run may also ask once to "Permit" them.
   No Azure DevOps "Environments" are needed: Deploy does not use them.
6. Prod approval: on the Prod service connection -> Approvals and checks -> Approvals -> add the approvers.

## Run
**Capture** (commit message) -> complete the pull request -> **Build** runs by itself -> **Deploy**:
- *Deploy to*: Test / Prod / Other (service connections from targets.yml)
- *Package type*: Managed (default) or Unmanaged
- *Other only*: service connection name and environment URL can be typed on the Run panel
- environment variables: one holding the Dev address -> choose "Target environment URL (Dev address replaced
  automatically)" or "Keep the value already in the target", or type any value in its box; any other variable -> type
  a value, or leave blank to keep the target's value (first deploy: the Dev value).

Deploy then, by itself:
1. **Dependencies**: checks the target. Missing solutions it can bring (from Git, another project's Build, or exported
   from the source environment) -> the run **pauses** and lists them; **Resume** imports them first, then this solution.
   Something it cannot bring (e.g. a managed third-party or Microsoft template solution) -> it **stops** before importing
   anything and says exactly what is missing and why.
2. **Environment variables**: automatic, as above. Canvas-app links get the target app's id.
3. **Connections**: uses connections shared with the pipeline's app user (the flow owner's first). Missing -> **pauses**
   with "create X, share with <app>"; **Resume** connects them and turns the flows on.

## Other directions (e.g. their environment -> yours)
Same template: set `devConnection`/`devEnvironmentUrl` to the source and `test_serviceConnection` (or `other_...`) to the
target. Nothing else changes.

## Third-party (managed) solutions
Capture lists them in `pipelines/config/vendor-solutions.json` with the version in the source. Either put their managed
zip in `dependencies/<UniqueName>/managed/` (Build adds it, Deploy installs it when missing), set their `source` there
(`github:owner/repo` or an https link), or install them in each target yourself.
