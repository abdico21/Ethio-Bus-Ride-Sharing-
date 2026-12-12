from app.payments.router import _payment_attempt_retry_action


def test_successful_payment_returns_existing_attempt():
    assert _payment_attempt_retry_action("succeeded", None) == "return_existing"


def test_refunded_payment_is_terminal_and_is_not_retried():
    assert _payment_attempt_retry_action("refunded", None) == "reject_terminal"


def test_pending_payment_with_checkout_returns_existing_attempt():
    assert _payment_attempt_retry_action("pending", "https://checkout.example/session") == "return_existing"


def test_open_attempts_without_checkout_can_retry_provider_initialization():
    assert _payment_attempt_retry_action("initiated", None) == "retry_checkout"
    assert _payment_attempt_retry_action("pending", None) == "retry_checkout"


def test_terminal_payment_attempts_are_never_retried():
    for terminal_status in ("failed", "cancelled", "expired", "rejected", "unknown"):
        assert _payment_attempt_retry_action(terminal_status, None) == "reject_terminal"
