# Phone number + password authentication (staging)

This staging-only flow avoids Supabase Phone Auth, SMS OTP, SMS vendors, and paid SMS usage.

## Security model
- A phone number is an account identifier, not a verified identity claim.
- Supabase Auth remains responsible for password hashing, sessions, refresh tokens, and JWTs.
- The Edge Function creates a stable opaque internal email alias from the normalized E.164 phone number. The alias is not a mailbox and is never shown to the user.
- The function uses the staging project's built-in server-side service-role secret; it is never shipped to a mobile app or Render.
- New accounts receive only the existing default passenger role. Driver, operator, and admin permissions remain subject to existing administrator approval and server-side role checks.
- Account recovery is administrator-assisted after independently checking the claimant. No SMS is sent and no phone ownership is claimed.

## Deployment
- Function: `supabase/functions/phone-password-auth/index.ts`
- Staging project: `dsfgquxloatkaewcrobl`
- Function JWT verification remains enabled. Mobile clients send the staging project's public anon key as both the `apikey` and bearer header.
- Apply migration `20261218150000_0030_phone_password_profile.sql` to staging only.
- Never deploy this function or migration to production without a separate review and explicit release approval.

## API contract
`POST /functions/v1/phone-password-auth`

Signup body:
```json
{"mode":"signup","phone":"+251912345678","password":"at-least-8-characters","full_name":"Passenger"}
```

Login body:
```json
{"mode":"login","phone":"+251912345678","password":"at-least-8-characters"}
```

The response contains a Supabase `refresh_token`. Mobile apps exchange it with `supabase.auth.setSession(refreshToken)`.

## Validation
1. Confirm the function is active in the staging Supabase project.
2. Apply the migration to staging.
3. Build all four staging apps.
4. Test phone/password signup, login, session persistence, email login, and server-side role restrictions.
5. Confirm the phone is always displayed/treated as unverified.
