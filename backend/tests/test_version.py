from app.version import read_app_version


def test_read_app_version_matches_fichier_version():
    version = read_app_version()
    assert version
    assert version != "0.0.0"
    parts = version.split(".")
    assert len(parts) == 3
    assert all(p.isdigit() for p in parts)
