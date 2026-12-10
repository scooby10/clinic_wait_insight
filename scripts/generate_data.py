"""Generate a larger, more realistic synthetic clinic dataset.

Writes data/generated/appointments.csv and data/generated/clinic_staffing.csv.
The output is deterministic (fixed random seed), so everyone gets the same files.

Scenario
--------
4 clinics, check-in hours 09:00-16:00, 14 days (2026-12-01 to 2026-12-14).
Waits follow the load on each clinician (appointments per clinician) plus noise.
Three cases are planted on purpose:

* Volume spike    CLINIC_B, 2026-12-13 15:00  - 12 appointments, normal staffing.
* Staffing spike  CLINIC_A, 2026-12-14 10:00  - normal volume, 1 clinician instead of 3.
* Counterexample  CLINIC_C, 2026-12-12 14:00  - 1 clinician but only 2 appointments,
                                                so the wait stays normal.

The counterexample shows that low staffing on its own does not always mean long waits.
One appointment has a consultation start before check-in, to exercise the data-quality rule.

Run from the repository root:  python scripts/generate_data.py
"""

import csv
import random
from datetime import datetime, timedelta
from pathlib import Path

SEED = 42
START_DATE = datetime(2026, 12, 1)
DAYS = 14
HOURS = range(9, 17)  # 09:00 to 16:00 check-in hours
CLINICS = {  # clinic -> usual clinicians on duty
    "CLINIC_A": 3,
    "CLINIC_B": 3,
    "CLINIC_C": 2,
    "CLINIC_D": 4,
}
MINUTES_PER_PATIENT_LOAD = 5  # average wait = 5 min x (appointments / clinicians)

# (clinic, date, hour) -> (appointments, clinicians)
PLANTED = {
    ("CLINIC_B", datetime(2026, 12, 13), 15): (12, 3),  # volume spike
    ("CLINIC_A", datetime(2026, 12, 14), 10): (6, 1),   # staffing spike
    ("CLINIC_C", datetime(2026, 12, 12), 14): (2, 1),   # low staffing, normal wait
}
INVALID_WAIT = ("CLINIC_D", datetime(2026, 12, 5), 11)  # one bad timestamp in this hour

OUT_DIR = Path(__file__).resolve().parent.parent / "data" / "generated"


def usual_appointments(rng: random.Random, clinicians: int) -> int:
    """Typical volume: about 2 patients per clinician per hour, give or take."""
    return max(2, round(clinicians * 2 + rng.uniform(-1, 1)))


def main() -> None:
    rng = random.Random(SEED)
    appointments, staffing = [], []
    appt_no = 0

    for day in range(DAYS):
        date = START_DATE + timedelta(days=day)
        for clinic, usual_clinicians in CLINICS.items():
            for hour in HOURS:
                key = (clinic, date, hour)
                if key in PLANTED:
                    count, clinicians = PLANTED[key]
                else:
                    clinicians = usual_clinicians
                    count = usual_appointments(rng, clinicians)

                hour_start = date.replace(hour=hour)
                staffing.append([clinic, hour_start.strftime("%Y-%m-%d %H:%M:%S"), clinicians])

                target_wait = MINUTES_PER_PATIENT_LOAD * count / clinicians
                spacing = 60 / count
                for i in range(count):
                    appt_no += 1
                    check_in = hour_start + timedelta(minutes=int(i * spacing + rng.uniform(0, spacing * 0.5)))
                    wait = max(1, round(target_wait + rng.uniform(-3, 3)))
                    start = check_in + timedelta(minutes=wait)
                    if key == INVALID_WAIT and i == 0:
                        start = check_in - timedelta(minutes=5)  # recorded before check-in
                    appointments.append([
                        f"G{appt_no:05d}",
                        clinic,
                        check_in.strftime("%Y-%m-%d %H:%M:%S"),
                        start.strftime("%Y-%m-%d %H:%M:%S"),
                    ])

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    with open(OUT_DIR / "appointments.csv", "w", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["appointment_id", "clinic_id", "check_in_at", "consultation_start_at"])
        writer.writerows(appointments)
    with open(OUT_DIR / "clinic_staffing.csv", "w", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["clinic_id", "hour_start", "clinicians_on_duty"])
        writer.writerows(staffing)

    print(f"Wrote {len(appointments)} appointments and {len(staffing)} staffing rows to {OUT_DIR}")


if __name__ == "__main__":
    main()
