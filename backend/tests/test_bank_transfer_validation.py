import pytest
from pydantic import ValidationError
from uuid import UUID

from app.payments.router import (
    BankTransferDecisionBody,
    BankTransferSubmissionBody,
)


BOOKING_ID = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")


def valid_submission(**overrides):
    values = {
        "booking_id": BOOKING_ID,
        "transfer_reference": "TXN-20261209-001",
        "sender_name": "Test Passenger",
        "sender_account_last4": "1234",
    }
    values.update(overrides)
    return values


def test_bank_transfer_submission_accepts_valid_reference_and_account_suffix():
    body = BankTransferSubmissionBody(**valid_submission())

    assert body.booking_id == BOOKING_ID
    assert body.transfer_reference == "TXN-20261209-001"
    assert body.sender_account_last4 == "1234"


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
