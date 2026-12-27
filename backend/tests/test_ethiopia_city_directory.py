from pydantic import ValidationError
import pytest

from app.api.v1.routes.admin import CityCreate
from app.ethiopia_city_directory import ETHIOPIA_CITIES


def test_ethiopia_city_directory_has_126_unique_city_region_pairs():
    assert len(ETHIOPIA_CITIES) == 126
    assert len({(name.casefold(), region) for name, region, _ in ETHIOPIA_CITIES}) == 126


def test_ethiopia_city_directory_covers_all_14_first_level_areas():
    assert {region for _, region, _ in ETHIOPIA_CITIES} == {
        "Addis Ababa",
        "Afar",
        "Amhara",
        "Benishangul-Gumuz",
        "Central Ethiopia",
        "Dire Dawa",
        "Gambella",
        "Harari",
        "Oromia",
        "Sidama",
        "Somali",
        "South Ethiopia",
        "South West Ethiopia Peoples",
        "Tigray",
    }


def test_ethiopia_city_directory_marks_each_first_level_capital():
    capitals = {name: region for name, region, is_capital in ETHIOPIA_CITIES if is_capital}
    assert len(capitals) == 14
    assert capitals["Addis Ababa"] == "Addis Ababa"
    assert capitals["Dire Dawa"] == "Dire Dawa"
    assert capitals["Bahir Dar"] == "Amhara"
    assert capitals["Adama"] == "Oromia"


def test_admin_city_model_accepts_city_town_and_unclassified_values():
    assert CityCreate(name="Addis Ababa", region="Addis Ababa", location_type="city").location_type == "city"
    assert CityCreate(name="Shakiso", region="Oromia", location_type="town").location_type == "town"
    assert CityCreate(name="New location", region="Oromia").location_type == "unspecified"


def test_admin_city_model_rejects_unverified_location_categories():
    with pytest.raises(ValidationError):
        CityCreate(name="Shakiso", region="Oromia", location_type="village")
