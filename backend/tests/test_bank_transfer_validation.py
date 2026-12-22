import pytest
from pydantic import ValidationError
from uuid import UUID

from app.payments.router import (
    BankTransferDecisionBody,
    BankTransferSubmissionBody,
    _bank_transfer_retry_matches,
)


BOOKING_ID = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")


def valid_submission(**overrides):
    values = {
        "booking_id": BOOKING_ID,
        "transfer_reference": "TXN-20261209-001",
        "sender_name": "Test Passenger",
        "sender_bank_name": "Commercial Bank of Ethiopia",
        "sender_account_last4": "1234",
    }
    values.update(overrides)
    return values


def prior_submission(**overrides):
    values = {
        "provider": "bank_transfer",
        "submission_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
        "booking_id": str(BOOKING_ID),
        "transfer_reference": "TXN-20261209-001",
        "sender_name": "Test Passenger",
        "sender_bank_name": "Commercial Bank of Ethiopia",
        "sender_account_last4": "1234",
    }
    values.update(overrides)
    return values


def test_bank_transfer_exact_idempotent_retry_matches_original_request():
    body = BankTransferSubmissionBody(**valid_submission(
        transfer_reference=" TXN-20261209-001 ",
        sender_name=" Test Passenger ",
    ))

    assert _bank_transfer_retry_matches(prior_submission(), body)


@pytest.mark.parametrize(
    "prior_overrides",
    [
        {"provider": "chapa"},
        {"submission_id": None},
        {"booking_id": "cccccccc-cccc-cccc-cccc-cccccccccccc"},
        {"transfer_reference": "TXN-OTHER-001"},
        {"sender_name": "Different Passenger"},
        {"sender_bank_name": "Awash Bank S.C."},
        {"sender_account_last4": "9999"},
    ],
)
def test_bank_transfer_idempotent_retry_rejects_changed_request(prior_overrides):
    body = BankTransferSubmissionBody(**valid_submission())

    assert not _bank_transfer_retry_matches(prior_submission(**prior_overrides), body)


def test_sender_bank_name_accepts_a_new_or_unlisted_ethiopian_bank():
    body = BankTransferSubmissionBody(**valid_submission(sender_bank_name="New Ethiopian Bank S.C."))
    assert body.sender_bank_name == "New Ethiopian Bank S.C."


@pytest.mark.parametrize("bank_name", ["", "A", "x" * 101])
def test_sender_bank_name_rejects_blank_or_oversized_values(bank_name):
    with pytest.raises(ValidationError):
        BankTransferSubmissionBody(**valid_submission(sender_bank_name=bank_name))


def test_bank_transfer_submission_accepts_valid_reference_and_account_suffix():
    body = BankTransferSubmissionBody(**valid_submission())

    assert body.booking_id == BOOKING_ID
    assert body.transfer_reference == "TXN-20261209-001"
    assert body.sender_account_last4 == "1234"
    assert body.sender_bank_name == "Commercial Bank of Ethiopia"


@pytest.mark.parametrize(
    "reference",
    ["", "123", "contains spaces", "reference<script>", "x" * 101],
)
def test_bank_transfer_submission_rejects_invalid_transfer_reference(reference):
    with pytest.raises(ValidationError):
        BankTransferSubmissionBody(**valid_submission(transfer_reference=reference))


@pytest.mark.parametrize("last4", ["123", "12345", "12a4", "abcd", ""])
def test_bank_transfer_submission_rejects_invalid_account_suffix(last4):
    with pytest.raises(ValidationError):
        BankTransferSubmissionBody(**valid_submission(sender_account_last4=last4))


@pytest.mark.parametrize("name", ["", "A", "x" * 121])
def test_bank_transfer_submission_rejects_invalid_sender_name(name):
    with pytest.raises(ValidationError):
        BankTransferSubmissionBody(**valid_submission(sender_name=name))


def test_bank_transfer_decision_requires_a_supported_decision_and_review_note():
    approved = BankTransferDecisionBody(
        decision="approved",
        review_note="Matched against receiving bank statement",
    )
    rejected = BankTransferDecisionBody(
        decision="rejected",
        review_note="Reference not found in bank statement",
    )

    assert approved.decision == "approved"
    assert rejected.decision == "rejected"


@pytest.mark.parametrize(
    ("decision", "note"),
    [
        ("paid", "Valid note"),
        ("approved", "no"),
        ("rejected", ""),
    ],
)
def test_bank_transfer_decision_rejects_invalid_decision_or_missing_note(decision, note):
    with pytest.raises(ValidationError):
        BankTransferDecisionBody(decision=decision, review_note=note)
