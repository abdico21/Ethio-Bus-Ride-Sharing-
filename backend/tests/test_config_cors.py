"""Tests for Settings.parse_cors_origins – the only validator in app/core/config.py."""
import pytest
from pydantic import ValidationError

from app.core.config import Settings


def cors(value):
    """Instantiate Settings with the given cors_origins value and return the parsed list."""
    return Settings(cors_origins=value).cors_origins


def test_json_array_string_is_parsed_into_list():
    result = cors('["https://app.example.com","https://admin.example.com"]')
    assert result == ["https://app.example.com", "https://admin.example.com"]


def test_json_array_string_with_whitespace_is_parsed():
    result = cors('[ "https://app.example.com" , "https://admin.example.com" ]')
    assert result == ["https://app.example.com", "https://admin.example.com"]


def test_empty_json_array_produces_empty_list():
    result = cors("[]")
    assert result == []


def test_comma_separated_string_is_split_and_stripped():
    result = cors("https://app.example.com, https://admin.example.com")
    assert result == ["https://app.example.com", "https://admin.example.com"]


def test_single_url_without_comma_becomes_one_element_list():
    result = cors("https://app.example.com")
    assert result == ["https://app.example.com"]


def test_empty_string_produces_empty_list():
    result = cors("")
    assert result == []


def test_whitespace_only_string_produces_empty_list():
    result = cors("   ")
    assert result == []


def test_comma_separated_ignores_blank_segments():
    result = cors("https://app.example.com,,https://admin.example.com,")
    assert result == ["https://app.example.com", "https://admin.example.com"]


def test_non_string_list_input_is_passed_through_unchanged():
    urls = ["https://app.example.com", "https://admin.example.com"]
    result = cors(urls)
    assert result == urls


def test_json_array_of_non_strings_raises_validation_error():
    with pytest.raises(ValidationError):
        cors("[1, 2, 3]")


def test_json_array_mixed_types_raises_validation_error():
    with pytest.raises(ValidationError):
        cors('["https://app.example.com", 42]')


def test_non_array_json_string_treated_as_comma_separated():
    # A JSON object string does not start with "[" so the validator
    # falls through to the comma-split branch rather than raising.
    result = cors('{"key": "value"}')
    assert result == ['{"key": "value"}']
