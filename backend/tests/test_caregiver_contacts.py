from tests.conftest import PASSWORD, auth, new_patient, patient_login, register


def reg_with_phone(client, email, phone, name):
    r = client.post("/auth/caregivers/register", json={
        "email": email, "password": PASSWORD, "display_name": name, "phone": phone})
    assert r.status_code == 201
    return r.json()["access_token"]


def setup(client):
    c1 = reg_with_phone(client, "a@example.com", "+91 98765 43210", "Ravi")
    pid = new_patient(client, c1).json()["id"]
    ptok = patient_login(client, pid, "1234").json()["access_token"]
    return c1, ptok, pid


def test_patient_sees_caregiver_phone_but_other_caregivers_do_not(client):
    c1, ptok, pid = setup(client)
    code = client.post(f"/patients/{pid}/pairing-codes", headers=auth(ptok)).json()["code"]
    c2 = reg_with_phone(client, "b@example.com", "+91 90000 11111", "Sita")
    assert client.post("/pairing/redeem", headers=auth(c2), json={"code": code}).status_code == 200

    as_patient = {x["display_name"]: x["phone"] for x in client.get(f"/patients/{pid}/caregivers", headers=auth(ptok)).json()}
    assert as_patient == {"Ravi": "+91 98765 43210", "Sita": "+91 90000 11111"}
    as_caregiver = client.get(f"/patients/{pid}/caregivers", headers=auth(c1)).json()
    assert all(x["phone"] is None for x in as_caregiver)


def test_pull_includes_active_contacts_primary_first_and_drops_revoked(client):
    c1, ptok, pid = setup(client)
    code = client.post(f"/patients/{pid}/pairing-codes", headers=auth(ptok)).json()["code"]
    c2 = reg_with_phone(client, "b@example.com", "+91 90000 11111", "Sita")
    client.post("/pairing/redeem", headers=auth(c2), json={"code": code})

    pulled = client.get("/sync/pull?device_uuid=d1", headers=auth(ptok)).json()
    names = [c["display_name"] for c in pulled["caregiver_contacts"]]
    assert names == ["Ravi", "Sita"] and pulled["caregiver_contacts"][0]["is_primary"] is True
    assert pulled["caregiver_contacts"][0]["phone"] == "+91 98765 43210"

    sita_id = [x for x in client.get(f"/patients/{pid}/caregivers", headers=auth(ptok)).json() if x["display_name"] == "Sita"][0]["caregiver_id"]
    client.delete(f"/patients/{pid}/caregivers/{sita_id}", headers=auth(ptok))
    again = client.get("/sync/pull?device_uuid=d1", headers=auth(ptok)).json()
    assert [c["display_name"] for c in again["caregiver_contacts"]] == ["Ravi"]


def test_caregiver_without_phone_listed_with_null(client):
    ctok = register(client, "np@example.com")["access_token"]
    pid = new_patient(client, ctok).json()["id"]
    ptok = patient_login(client, pid, "1234").json()["access_token"]
    contacts = client.get("/sync/pull?device_uuid=d1", headers=auth(ptok)).json()["caregiver_contacts"]
    assert contacts[0]["phone"] is None
