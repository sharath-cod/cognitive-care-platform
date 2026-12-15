from tests.conftest import auth, new_patient, patient_login, register


def setup_two(client):
    a = register(client, "a@example.com")["access_token"]
    b = register(client, "b@example.com")["access_token"]
    pa = new_patient(client, a, name="PatA").json()["id"]
    pb = new_patient(client, b, pin="5555", name="PatB").json()["id"]
    return a, b, pa, pb


def test_caregiver_cannot_read_other_caregivers_patient(client):
    a, b, pa, pb = setup_two(client)
    assert client.get(f"/patients/{pa}", headers=auth(a)).status_code == 200
    r = client.get(f"/patients/{pa}", headers=auth(b))
    assert r.status_code == 403 and r.json()["error"]["code"] == "forbidden"


def test_nonexistent_and_unauthorised_look_identical(client):
    a, b, pa, _ = setup_two(client)
    x = client.get(f"/patients/{pa}", headers=auth(b))
    y = client.get("/patients/00000000-0000-0000-0000-000000000000", headers=auth(b))
    assert x.status_code == y.status_code == 403
    assert x.json()["error"]["message"] == y.json()["error"]["message"]


def test_every_patient_scoped_route_denies_outsiders(client):
    a, b, pa, _ = setup_two(client)
    h = auth(b)
    calls = [
        client.get(f"/patients/{pa}", headers=h),
        client.patch(f"/patients/{pa}", headers=h, json={"preferred_name": "Hacked"}),
        client.put(f"/patients/{pa}/pin", headers=h, json={"new_pin": "0000"}),
        client.get(f"/patients/{pa}/caregivers", headers=h),
        client.get(f"/patients/{pa}/consents", headers=h),
        client.get(f"/patients/{pa}/audit-logs", headers=h),
        client.post(f"/patients/{pa}/pairing-codes", headers=h),
        client.post(f"/patients/{pa}/consents", headers=h,
                    json={"purpose": "analytics", "granted": True, "policy_version": "v1"}),
    ]
    assert [c.status_code for c in calls] == [403] * len(calls)
    assert client.get(f"/patients/{pa}", headers=auth(a)).json()["preferred_name"] == "PatA"  # untouched


def test_patient_list_only_shows_own(client):
    a, b, pa, pb = setup_two(client)
    assert [p["id"] for p in client.get("/patients", headers=auth(a)).json()] == [pa]
    assert [p["id"] for p in client.get("/patients", headers=auth(b)).json()] == [pb]


def test_patient_cannot_access_other_patient_or_create(client):
    a, b, pa, pb = setup_two(client)
    ptok = patient_login(client, pa, "1234").json()["access_token"]
    assert client.get(f"/patients/{pa}", headers=auth(ptok)).status_code == 200
    assert client.get(f"/patients/{pb}", headers=auth(ptok)).status_code == 403
    assert new_patient(client, ptok).status_code == 403
    assert [p["id"] for p in client.get("/patients", headers=auth(ptok)).json()] == [pa]


def test_no_token_on_patient_routes(client):
    a, _, pa, _ = setup_two(client)
    assert client.get(f"/patients/{pa}").status_code == 401
    assert client.get("/patients").status_code == 401


def test_denied_access_is_audited_on_the_patient(client):
    a, b, pa, _ = setup_two(client)
    client.get(f"/patients/{pa}", headers=auth(b))
    logs = client.get(f"/patients/{pa}/audit-logs", headers=auth(a)).json()
    assert "access.denied" in [l["action"] for l in logs]


def test_patient_update_by_authorised_caregiver(client):
    a, _, pa, _ = setup_two(client)
    r = client.patch(f"/patients/{pa}", headers=auth(a), json={"primary_language": "hi", "birth_year": 1948})
    assert r.status_code == 200 and r.json()["primary_language"] == "hi" and r.json()["birth_year"] == 1948
    assert client.patch(f"/patients/{pa}", headers=auth(a), json={"birth_year": 1800}).status_code == 422
    assert client.patch(f"/patients/{pa}", headers=auth(a), json={"preferred_name": None}).status_code == 422
