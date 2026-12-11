# CircleCI staging deployment and release operations

This repository uses CircleCI for CI validation and controlled deployment of the **staging** FastAPI service. Production is deliberately excluded: these workflows do not deploy to `main`, do not deploy production services, and do not apply production migrations.

## What runs

- **Staging validation:** backend tests against PostgreSQL, a clean local Supabase migration rebuild plus backend tests, and analyze/tests for Passenger, Driver, Operator, and Admin Flutter apps.
- **Staging deployment:** after every staging validation job passes, CircleCI disables Render's direct commit autodeploy, deploys the exact validated `CIRCLE_SHA1` to the staging Render service, waits for the Render deploy to become `live`, then checks `/health`.
- **Deployment marker:** the deploy job stores `release-markers/staging-deploy.json` as a CircleCI artifact. It records environment, commit, Render service/deploy IDs, health URL, workflow ID, and UTC timestamp.
- **Rollback:** a separate parameterized workflow requires a manual approval, checks that the requested prior Render deploy is successful, disables autodeploy, invokes Render's rollback endpoint, waits for the rollback to become live, checks health, and stores a rollback marker artifact.
- **Version release validation:** tags matching `vMAJOR.MINOR.PATCH` run the backend, Supabase migration, and all four Flutter validation jobs. The tag must point to a commit already contained in `staging`. This workflow validates releases only; it does not deploy production.

## One-time CircleCI setup

1. In CircleCI, connect the GitHub project `abdico21/Ethio-Bus-Ride-Sharing-` and ensure the `staging` branch is enabled for pipelines.
2. Create a restricted CircleCI context named `ethio-bus-staging-deploy`.
3. Add `RENDER_API_KEY` to that context. Use a Render API key with only the permissions needed to update and deploy/rollback the staging service. Never put this key in Git or a pipeline parameter.
4. Restrict the context to this CircleCI project and authorized maintainers. The service ID is configured in the checked-in workflow:
   - Service: `ethio-bus-api-staging-90so`
   - Service ID: `srv-dcaqpf2vcj2c73au1650`
   - URL: `https://ethio-bus-api-staging-90so.onrender.com`
   - Health check: `https://ethio-bus-api-staging-90so.onrender.com/health`
5. **Before merging this PR**, open the staging service in Render → Settings → Auto-Deploy and set it to **Off**. The service currently has commit-based autodeploy enabled, which could deploy the first merge before CircleCI finishes validation. The CircleCI deploy job also enforces `autoDeployTrigger: off` before each controlled deploy. From then on, CircleCI is the deployment controller for this staging service. This does not change any production service.

## Run a staging rollback

Use CircleCI's **Trigger Pipeline** for branch `staging` and set these pipeline parameters:

```json
{
  "rollback": true,
  "rollback_deploy_id": "dep-PASTE_A_PREVIOUS_SUCCESSFUL_DEPLOY_ID"
}
```

The pipeline pauses at **Approve Staging Rollback**. Approve only after confirming the target deploy ID from the Render staging Deploys page. The target must be a previous successful deploy (Render status `live` or `deactivated`). The rollback job records both the target deploy and the newly created rollback deploy.

Do not use a production deploy ID. The configured service ID is the staging service only.

## Validate a version release

After the intended commit has passed staging validation and is contained in `staging`, create and push a semantic version tag, for example:

```bash
git tag v1.0.0 <staging-commit-sha>
git push origin v1.0.0
```

CircleCI validates the tag, commit ancestry, backend, migrations, and four Flutter apps. A passing tag is a validated release marker, not authorization to deploy production.

## Operational notes

- CircleCI config changes must be validated by CircleCI after this PR is opened; no CircleCI CLI or CircleCI connector is available in this ChatGPT session to run remote validation or trigger a pipeline directly.
- The deploy job polls Render for up to 10 minutes and then checks the service health endpoint.
- Render API rollback does not itself disable autodeploy. The workflow explicitly disables autodeploy before requesting rollback to prevent a later commit from immediately undoing it.
- Render rollback restores a prior service deploy/build artifact; it does not reverse database migrations or restore database contents. Use forward-only, backward-compatible database migrations and a separate database recovery plan.
- The staging service is currently on Render's free plan. Free-plan cold starts or platform limits can affect deploy/health-check timing; investigate the actual CircleCI and Render logs before treating a timeout as an application regression.
