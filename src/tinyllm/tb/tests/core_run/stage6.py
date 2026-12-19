"""Whole-core functional campaigns for the approved 6A–6C cases."""
from .cases import run_jobs
from tools.ddr_image.source import check_equal, sha


def fixture_campaign(out, artifact, campaign):
    from .fixture import IDS, fixture_runner

    run, model, _, _ = fixture_runner(artifact, out / "ddr/model.bin", out)
    fixtures = {}

    def golden(name, ids, cache=None):
        previous = 0 if cache is None else cache[0][0].shape[-2]
        path, output = run(name, model, ids, previous, cache, final_token_only=True)
        fixtures[name] = sha(path)
        return output

    def equivalent(first, last):
        check_equal(first.logit_codes, last.logit_codes, "final logits across command splits")
        check_equal(first.token_ids, last.token_ids, "final token across command splits")
        for layer, (a, b) in enumerate(zip(first.cache, last.cache)):
            for kind, (x, y) in enumerate(zip(a, b)):
                check_equal(x, y, f"KV layer {layer} kind {kind} across command splits")

    if campaign == "short":
        golden("stage6-id6", [6])
        jobs = [("6A-01", ["6A-01"], "6A-01", ["stage6-id6"])]
    elif campaign == "split":
        ids = (IDS * 7)[:65]
        full = golden("prefill65", ids)
        prefix = golden("prefill62", ids[:62])
        equivalent(full, golden("append3", ids[62:], prefix.cache))
        jobs = [("6A-03", ["6A-03"], "6A-03", ["prefill65", "prefill62", "append3"])]
    elif campaign in ("generate", "decode-short"):
        output = golden("generate-prefill", IDS[:3])
        ids = [output.token_ids.item()]
        for step in range(1, 3 if campaign == "generate" else 2):
            output = golden(f"generate-{step}", ids[-1:], output.cache)
            ids.append(output.token_ids.item())
        check_equal(ids, [30, 824, 31][:len(ids)], "approved short-generation IDs")
        jobs = [
            ("6B-01", ["6B-01"], "6B-01", ["generate-prefill", "generate-1", "generate-2"]),
            ("6B-02", ["6B-02"], "6B-02", ["generate-prefill", "generate-1"]),
        ]
        if campaign == "decode-short":
            jobs = [("decode-L3", ["6D-02", "6D-03"], "6D-03", ["generate-prefill", "generate-1"])]
    elif campaign in ("context", "decode-long", "prefill-measure"):
        prompt = (IDS * 52)[:511]
        prefix = golden("prefill511", prompt)
        feedback = prefix.token_ids.item()
        decoded = golden("append512", [feedback], prefix.cache)
        check_equal([feedback, decoded.token_ids.item()], [198, 19], "approved long-generation IDs")
        if campaign != "decode-long":
            equivalent(golden("prefill512", prompt+[feedback]), decoded)
        jobs = [("maximum-context", ["6B-03", "6A-04"], "6B-03",
                 ["prefill511", "append512", "prefill512"])]
        if campaign == "decode-long":
            jobs = [("decode-L511", ["6D-02", "6D-03"], "6D-03", ["prefill511", "append512"])]
        if campaign == "prefill-measure":
            jobs = [("prefill-T512", ["6D-02", "6D-05"], "6D-05", ["one", "prefill512"])]
    else:
        prefill = golden("recovery-prefix", IDS[:3])
        for name, id_, previous in (("prefix-retry", 17, 3), ("token-retry", 17, 2)):
            cache = tuple((k[:, :, :previous], v[:, :, :previous]) for k, v in prefill.cache)
            golden(name, [id_], cache)
        golden("fault-decode", IDS[3:4], prefill.cache)
        jobs = [
            ("6C-01", ["6C-01"], "6C-01", ["recovery-prefix", "prefix-retry"]),
            ("6C-02", ["6C-02"], "6C-02", ["one"]),
            ("6C-03", ["6C-03"], "6C-03", ["recovery-prefix", "token-retry"]),
            *[(case, [case], case, ["recovery-prefix", "fault-decode", retry])
              for case, retry in (("6C-04", "prefix-retry"), ("6C-05", "prefix-retry"), ("6C-06", "one"))],
        ]
    result = run_jobs(out, jobs)
    result["fixtures_sha256"] = fixtures
    if campaign in ("context", "prefill-measure"):
        result["prefill512_input"] = prompt+[feedback]
    return result


def short(out, artifact):
    return fixture_campaign(out, artifact, "short")


def split(out, artifact):
    return fixture_campaign(out, artifact, "split")


def generate(out, artifact):
    return fixture_campaign(out, artifact, "generate")


def context(out, artifact):
    return fixture_campaign(out, artifact, "context")


def recover(out, artifact):
    return fixture_campaign(out, artifact, "recover")


def decode_short(out, artifact):
    return fixture_campaign(out, artifact, "decode-short")


def decode_long(out, artifact):
    return fixture_campaign(out, artifact, "decode-long")


def prefill_measure(out, artifact):
    return fixture_campaign(out, artifact, "prefill-measure")


def calibrate(out, _artifact):
    return run_jobs(out, [("ddr-s2", ["6D-01"], "6D-01", [])])


def options(out, _artifact):
    return run_jobs(out, [("decode-options", ["6D-02", "6D-04"], "6D-04", ["one"])])
