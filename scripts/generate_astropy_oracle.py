#!/usr/bin/env python3
"""
Deterministic Golden Astrometric Oracle Generator for Stellarium Bridge.

Generates independent reference fixtures for coordinate conversions, 3D direction vectors,
and ICRS <-> FK5 J2000.0 frame transformations using Astropy / pyerfa when installed.

Usage:
    python3 scripts/generate_astropy_oracle.py

Dependencies (development-time only; not required to build or run Stellarium Bridge):
    pip install astropy erfa
"""

import json
import math
import sys
from pathlib import Path

try:
    import astropy
    import astropy.units as u
    from astropy.coordinates import SkyCoord, ICRS, FK5
    import erfa
except ImportError as exc:
    sys.stderr.write(
        "Astropy/ERFA not installed in this Python environment ({}).\n"
        "Install with `pip install astropy erfa` to regenerate live oracle fixtures.\n".format(exc)
    )
    sys.exit(2)


def unit_vector(ra_deg: float, dec_deg: float) -> list[float]:
    a = math.radians(ra_deg)
    d = math.radians(dec_deg)
    return [math.cos(d) * math.cos(a), math.cos(d) * math.sin(a), math.sin(d)]


def main() -> None:
    test_positions = [
        ("vernal_equinox", 0.0, 0.0),
        ("north_celestial_pole", 0.0, 90.0),
        ("south_celestial_pole", 180.0, -90.0),
        ("galactic_center_approx", 266.416837, -29.007810),
        ("bubble_nebula_ngc7635", 350.20125, 61.20166666666667),
        ("m31_andromeda", 10.684708333333333, 41.26875),
        ("polaris", 37.95456067, 89.26410897),
        ("orion_m42", 83.82208333333333, -5.391111111111111),
        ("southern_cross_acrux", 186.64956333333334, -63.099093333333334),
    ]

    icrs_to_fk5 = []
    for name, ra, dec in test_positions:
        c_icrs = SkyCoord(ra=ra * u.deg, dec=dec * u.deg, frame=ICRS())
        c_fk5 = c_icrs.transform_to(FK5(equinox="J2000"))
        icrs_to_fk5.append(
            {
                "id": name,
                "inputFrame": "icrs",
                "outputFrame": "j2000",
                "inputRADeg": ra,
                "inputDecDeg": dec,
                "expectedRADeg": float(c_fk5.ra.deg),
                "expectedDecDeg": float(c_fk5.dec.deg),
                "inputVector": unit_vector(ra, dec),
                "expectedVector": unit_vector(float(c_fk5.ra.deg), float(c_fk5.dec.deg)),
            }
        )

    payload = {
        "metadata": {
            "astropyVersion": astropy.__version__,
            "erfaVersion": erfa.__version__,
            "model": "IAU 2006 / SOFA iauBi00 frame bias (ICRS <-> FK5 J2000.0)",
            "toleranceArcsec": 1e-4,
            "generatedBy": "scripts/generate_astropy_oracle.py",
        },
        "icrsToFk5J2000": icrs_to_fk5,
    }

    out_path = Path(__file__).resolve().parent.parent / "Tests" / "Fixtures" / "astrometric-reference-vectors.json"
    out_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {out_path}")


if __name__ == "__main__":
    main()
