-- Deferred double-entry validation for wallet journals.
create or replace function public.assert_wallet_journal_balanced()
returns trigger language plpgsql set search_path = '' as $$
declare target_journal_id uuid;
begin
 if tg_table_name = 'wallet_journals' then target_journal_id := new.id;
 else target_journal_id := new.journal_id; end if;
 if (select count(*) from public.wallet_entries where journal_id = target_journal_id) < 2 then
   raise exception 'Wallet journal % must contain at least two entries', target_journal_id;
 end if;
 if exists (select 1 from public.wallet_entries where journal_id = target_journal_id
   group by currency having
   sum(case when direction = 'debit' then amount_minor else 0 end) <>
   sum(case when direction = 'credit' then amount_minor else 0 end)) then
   raise exception 'Wallet journal % is not balanced by currency', target_journal_id;
 end if;
 return null;
end; $$;
create constraint trigger wallet_journal_balance_on_journal after insert on public.wallet_journals
 deferrable initially deferred for each row execute function public.assert_wallet_journal_balanced();
create constraint trigger wallet_journal_balance_on_entry after insert on public.wallet_entries
 deferrable initially deferred for each row execute function public.assert_wallet_journal_balanced();
