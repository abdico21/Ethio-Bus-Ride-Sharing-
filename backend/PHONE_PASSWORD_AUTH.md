# Phone number + password authentication (staging)

This staging-only flow avoids Supabase Phone Auth, SMS OTP, SMS vendors, and paid SMS usage.

## Security model

- A phone number is used as a username; it is **not verified** and must never be presented as proof of identity.
- Password hashing, sessions, refresh tokens, and JWTs remain managed by Supabase Auth.
- The API derives a stable opaque internal email alias from the normalized E.164 phone number. The alias is not a mailbox and is never shown to the user.
- The API creates users through the Supabase Auth Admin API with email confirmation set only for that internal alias. This does not verify ownership of the real phone number.
- New users receive only the existing default passenger role. Driver, operator, and admin permissions remain subject to existing server-side application/approval workflows. Public registration never grants admin access.
- Account recovery must be handled by an administrator after checking the claimant independently. Do not offer SMS-based reset or imply the phone number is verified.

## Staging API environment

Set these variables on the **staging Render service only**:

- `SUPABASE_URL`: staging Supabase project URL.
- `SUPABASE_ANON_KEY`: staging project's anon/publishable key.
- `SUPABASE_SERVICE_ROLE_KEY`: staging project's service-role secret. Store only in Render's secret environment; never put it in GitHub, Flutter `--dart-define`, APKs, or client code.

Do not add these values to production. The API fails closed when required values are missing.

## Database

Apply migration `20261218150000_0030_phone_password_profile.sql` to the staging Supabase project only. It stores the phone identifier in `profiles.phone_e164` and preserves the default passenger role. It does not enable the hosted Phone provider.

## Endpoints

- `POST /api/v1/auth/phone/signup`: `{ "phone": "+2519...", "password": "...", "full_name": "..." }`
- `POST /api/v1/auth/phone/login`: `{ "phone": "+2519...", "password": "..." }`

Both return a Supabase refresh token for the mobile app to exchange using `supabase.auth.setSession(refreshToken)`.

## Operations

1. Apply the migration to staging.
2. Add the three staging-only Render variables above.
3. Deploy the staging API.
4. Build all four staging apps and test sign-up, sign-in, session persistence, role restrictions, and existing email sign-in.
5. Keep production configuration and production data untouched.
