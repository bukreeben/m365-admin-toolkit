import backup_check


def test_package_exposes_a_version() -> None:
    assert backup_check.__version__ == "0.1.0"
