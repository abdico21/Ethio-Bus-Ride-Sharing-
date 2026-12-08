-- Private bank-transfer proof storage for staging.
-- Object layout: {payer_user_id}/{operator_id}/{booking_id}/{uuid}.{jpg|png|webp}
-- Only the payer can upload while the submission is pending. The payer and
-- the operator that owns the fleet can read the object through authenticated Storage.

begin;

alter table public.bank_transfer_submissions
  add column if not exists proof_object_path text;

alter table public.bank_transfer_submissions
  drop constraint if exists bank_transfer_submissions_proof_object_path_check;

alter table public.bank_transfer_submissions
  add constraint bank_transfer_submissions_proof_object_path_check
  check (proof_object_path is null or char_length(proof_object_path) between 1 and 500);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'bank-transfer-proofs',
  'bank-transfer-proofs',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp']::text[]
)
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

create or replace function private.can_access_bank_transfer_proof(
  p_object_name text,
  p_action text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select
    (select auth.uid()) is not null
    and p_action in ('upload', 'read')
    and exists (
      select 1
      from public.bank_transfer_submissions s
      join public.operators op on op.id = s.operator_id
      where s.payer_user_id::text = (storage.foldername(p_object_name))[1]
        and s.operator_id::text = (storage.foldername(p_object_name))[2]
        and s.booking_id::text = (storage.foldername(p_object_name))[3]
        and (
          (
            p_action = 'upload'
            and s.payer_user_id = (select auth.uid())
            and s.status = 'pending'
          )
          or
          (
            p_action = 'read'
            and (
              s.payer_user_id = (select auth.uid())
              or op.owner_user_id = (select auth.uid())
            )
          )
        )
    );
$function$;

revoke all on function private.can_access_bank_transfer_proof(text, text) from public, anon, authenticated;
grant execute on function private.can_access_bank_transfer_proof(text, text) to authenticated;

create policy bank_transfer_proof_insert
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'bank-transfer-proofs'
  and private.can_access_bank_transfer_proof(name, 'upload')
);

create policy bank_transfer_proof_select
on storage.objects
for select
to authenticated
using (
  bucket_id = 'bank-transfer-proofs'
  and private.can_access_bank_transfer_proof(name, 'read')
);

commit;
