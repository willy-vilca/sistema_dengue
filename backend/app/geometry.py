"""Small, deterministic geographic primitives for local GeoJSON polygons (WGS84)."""

from math import cos, hypot, isfinite, radians

from .errors import fail

EPSILON = 1e-10


def _cross(a, b, c):
    return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])


def _on_segment(a, b, p):
    return abs(_cross(a, b, p)) <= EPSILON and all(
        min(a[i], b[i]) - EPSILON <= p[i] <= max(a[i], b[i]) + EPSILON for i in (0, 1)
    )


def _intersects(a, b, c, d):
    if any(
        (_on_segment(a, b, c), _on_segment(a, b, d), _on_segment(c, d, a), _on_segment(c, d, b))
    ):
        return True
    return _cross(a, b, c) * _cross(a, b, d) < 0 and _cross(c, d, a) * _cross(c, d, b) < 0


def validate_polygon(value: dict | None) -> dict | None:
    if value is None:
        return None
    if set(value) != {"type", "coordinates"} or value.get("type") != "Polygon":
        raise ValueError("Usa un polígono GeoJSON.")
    rings = value["coordinates"]
    if not isinstance(rings, list) or len(rings) != 1:
        raise ValueError("El perímetro debe tener un contorno simple, sin agujeros.")
    ring = rings[0]
    if not isinstance(ring, list) or not 4 <= len(ring) <= 151:
        raise ValueError("Dibuja entre 3 y 150 vértices.")
    for p in ring:
        if (
            not isinstance(p, list)
            or len(p) != 2
            or any(type(x) not in (float, int) or not isfinite(x) for x in p)
            or not -180 <= p[0] <= 180
            or not -85 <= p[1] <= 85
        ):
            raise ValueError("Coordenadas del perímetro inválidas.")
    if ring[0] != ring[-1] or len({tuple(p) for p in ring[:-1]}) != len(ring) - 1:
        raise ValueError("Cierra el perímetro sin repetir vértices.")
    if max(p[0] for p in ring) - min(p[0] for p in ring) >= 180:
        raise ValueError("El perímetro local no puede cruzar el antimeridiano.")
    area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(ring, ring[1:], strict=False))
    if abs(area) <= EPSILON:
        raise ValueError("El perímetro debe encerrar un área.")
    edges = list(zip(ring, ring[1:], strict=False))
    for i, (a, b) in enumerate(edges):
        for j in range(i + 2, len(edges)):
            if i == 0 and j == len(edges) - 1:
                continue
            if _intersects(a, b, *edges[j]):
                raise ValueError("El perímetro no debe cruzarse consigo mismo.")
    return {"type": "Polygon", "coordinates": [ring]}


def contains(polygon: dict | None, lat: float, lng: float) -> bool:
    if not polygon:
        return False
    p = (lng, lat)
    inside = False
    ring = polygon["coordinates"][0]
    for a, b in zip(ring, ring[1:], strict=False):
        if _on_segment(a, b, p):
            return True
        if (a[1] > lat) != (b[1] > lat):
            if lng < (b[0] - a[0]) * (lat - a[1]) / (b[1] - a[1]) + a[0]:
                inside = not inside
    return inside


def distance_m(lat1, lng1, lat2, lng2):
    """Local equirectangular distance; used only to flag possible nearby duplicates."""
    return 111_195 * hypot(lat2 - lat1, (lng2 - lng1) * cos(radians((lat1 + lat2) / 2)))


def require_contains(polygon, lat, lng):
    if not contains(polygon, lat, lng):
        fail(422, "outside_sector", "La ubicación debe estar dentro del perímetro del sector.")
