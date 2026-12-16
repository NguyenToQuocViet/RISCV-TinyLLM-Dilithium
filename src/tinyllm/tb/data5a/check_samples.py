"""Score original-coordinate samples and exercise each failure independently."""
from collections import Counter
from dataclasses import dataclass, replace


@dataclass(frozen=True)
class Sample:
    stream: str
    coordinate: tuple
    value: int
    lane: int
    cycle: int


def linear_coordinate(tag, column, lane, mask, *, qk_projection=False, head=False):
    """Decode §9.5.1 for Linear, excluding masked lanes and LM replica lanes."""
    if not (mask >> lane) & 1 or head and lane % 3:
        return None
    tile_or_round = tag & 255
    token = (tag >> 8) & 511
    split = (tag >> 17) & 1
    op = (tag >> 18) & 15
    layer = (tag >> 22) & 31
    if split:
        group, replica = divmod(lane, 3)
        token += replica
        tile = 3*tile_or_round+group
    else:
        token += lane
        tile = tile_or_round
    if qk_projection:
        column = column//2 + 32*(column % 2)
    return layer, op, token, 64*tile+column


def score(expected, actual):
    by_stream = {}
    for sample in expected:
        by_stream.setdefault(sample.stream, []).append(sample.coordinate)
    reference = {(sample.stream, sample.coordinate): sample for sample in expected}
    if len(reference) != len(expected):
        raise ValueError("duplicate expected coordinate")
    seen = set()
    counts = Counter()
    diagnostic = None
    for sample in actual:
        key = sample.stream, sample.coordinate
        ref = reference.get(key)
        if ref is None:
            diagnostic = "unexpected_coordinate"
        elif key in seen:
            diagnostic = "duplicate"
        elif sample.coordinate != by_stream[sample.stream][counts[sample.stream]]:
            diagnostic = "order"
        elif sample.lane != ref.lane:
            diagnostic = "lane"
        elif sample.value != ref.value:
            diagnostic = "value"
        if diagnostic:
            break
        seen.add(key)
        counts[sample.stream] += 1
    else:
        ref = next((s for k, s in reference.items() if k not in seen), None)
        diagnostic = "missing" if ref else None
        sample = None
    return dict(expected=len(expected), observed=len(actual), matched=len(seen), hits=int(diagnostic is not None),
                first_mismatch=dict(reason=diagnostic, expected=vars(ref) if ref else None,
                                    actual=vars(sample) if sample else None) if diagnostic else None)


def selftest():
    tag = (2 << 22) | (1 << 18) | (1 << 17) | (5 << 8) | 1
    coords = [linear_coordinate(tag, 3, lane, 0b111111111, qk_projection=True) for lane in (0, 3, 6)]
    expected_coords = [(2, 1, 5, 225), (2, 1, 5, 289), (2, 1, 5, 353)]
    if coords != expected_coords or linear_coordinate(tag, 3, 6, 1) is not None:
        raise ValueError("V-MẪU: tag/π/mask decode")
    expected = [Sample("sat", coord, value, lane, cycle)
                for coord, value, lane, cycle in zip(expected_coords, (-79, 33, 5), (0, 3, 6), (10, 11, 12))]
    secondary = Sample("kv_wr", (2, 1, 5, 33), 8, 0, 9)
    expected.append(secondary)
    a, b, c, d = expected
    variants = {
        "clean": ([d, a, b, c], None),
        "drop": ([d, a, b], "missing"),
        "repeat": ([d, a, a, b, c], "duplicate"),
        "reorder": ([d, b, a, c], "order"),
        "sign": ([d, replace(a, value=a.value & 255), b, c], "value"),
        "lane": ([d, replace(a, lane=3), b, c], "lane"),
        "bit": ([d, replace(a, value=a.value ^ 1), b, c], "value"),
    }
    results = {}
    for name, (actual, reason) in variants.items():
        result = score(expected, actual)
        got = (result["first_mismatch"] or {}).get("reason")
        if got != reason:
            raise ValueError(f"V-MẪU {name}: expected {reason}, got {got}")
        results[name] = dict(status="PASS", **result)
    return results
