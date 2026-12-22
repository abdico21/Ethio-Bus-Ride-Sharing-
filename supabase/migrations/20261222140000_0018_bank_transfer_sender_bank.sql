-- Record the passenger's originating bank for manual bank-transfer reconciliation.
-- Backward-compatible default keeps existing submissions and older clients readable.

begin;

alter table public.bank_transfer_submissions
  add column if not exists sender_bank_name text not null default 'Unknown (legacy app)';

alter table public.bank_transfer_submissions
  drop constraint if exists bank_transfer_submissions_sender_bank_name_check;

alter table public.bank_transfer_submissions
  add constraint bank_transfer_submissions_sender_bank_name_check
  check (char_length(trim(sender_bank_name)) between 2 and 100);

-- Transaction references are only guaranteed unique within the sending bank.
alter table public.bank_transfer_submissions
  drop constraint if exists bank_transfer_submissions_operator_id_transfer_reference_key;

alter table public.bank_transfer_submissions
  add constraint bank_transfer_submissions_operator_bank_reference_key
  unique (operator_id, sender_bank_name, transfer_reference);

comment on column public.bank_transfer_submissions.sender_bank_name is
  'Name of the Ethiopian bank from which the passenger sent the transfer; free-text permits newly licensed banks.';

commit;
