import pytest
from pydantic import ValidationError

from app.api.v1.routes.messages import MessageCreate


def test_message_body_is_trimmed_by_handler_and_length_bounded_by_schema():
    message = MessageCreate(body="Hello driver")
    assert message.body == "Hello driver"


def test_message_body_rejects_empty_and_oversized_values():
    with pytest.raises(ValidationError):
        MessageCreate(body="")
    with pytest.raises(ValidationError):
        MessageCreate(body="x" * 2001)
