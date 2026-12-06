# Admin App operations

The Flutter Admin App authenticates with the dedicated Ethio Bus Supabase Auth project and sends the user's access token to the FastAPI `/api/v1/admin` endpoints. The backend verifies the token and requires the `admin` role; hiding UI controls is not an authorization boundary.

## Screens

- **Overview:** platform metrics and pending user, operator, and vehicle approvals.
- **Users:** paginated account list.
- **Fleet:** operator and vehicle lists, plus route activation/deactivation.
- **Trips:** trip oversight, confirmed passenger counts, and administrative status controls.
- **Activity:** recent audit log entries.

## Administrative controls

- User and operator statuses: `active`, `suspended`, or `rejected`.
- Vehicle approval maps the UI's Approve action to the database enum value `verified` (not `active`).
- Route activation is audited.
- Trip status updates are audited. Admin status controls are privileged operational overrides; use them only with an authorized reason and established incident procedures.

All list endpoints are bounded and support pagination. The current Flutter lists request the first page. Route CRUD, driver reassignment, and bulk operations are not implemented in this stage.

## Configuration

Build with the dedicated staging values supplied at build time:

```bash
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR-ETHIO-BUS-PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_KEY \
  --dart-define=API_BASE_URL=https://YOUR-RENDER-SERVICE.onrender.com/api/v1
```

Never place a Supabase service-role key or database password in the Flutter app. Do not use production WiseSell AI credentials or projects.
