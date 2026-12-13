"""Bit-exactness of the fast runtime helpers and of FastContractRuntime on the tiny artifact fixture."""
import pytest
import torch

from ptq.contract import search
from ptq.evaluation import fast as fast_eval
from ptq.contract import fast_runtime as fast
from ptq.contract.runtime import ContractRuntime
from ptq.contract.integer import multiply_shift, round_divide, round_shift
from .helpers import small_artifact_runtime


def _values(bound, count=4000, seed=0):
    generator = torch.Generator().manual_seed(seed)
    values = torch.randint(-bound, bound+1, (count,), generator=generator)
    return torch.cat((values, torch.tensor([0, 1, -1, bound, -bound])))


@pytest.mark.parametrize("shift", [-3, 0, 1, 2, 7, 15, 20, 28])
def test_multiply_shift_matches_reference_including_ties(shift):
    values = _values(1 << 20)
    for multiplier in (1, 3, 32768, 65535, -16748477, 1 << 24):
        expected = multiply_shift(values, torch.tensor(multiplier), torch.tensor(shift))
        assert torch.equal(fast.exact_multiply_shift(values, torch.tensor(multiplier), torch.tensor(shift)), expected)
    ties = torch.arange(-64, 65) * (1 << max(shift, 0)) // 2
    assert torch.equal(fast.exact_round_shift(ties, torch.tensor(shift)), round_shift(ties, torch.tensor(shift)))


def test_multiply_shift_int64_and_bigint_paths():
    values = _values(1 << 32)
    multiplier, shift = torch.tensor(16753621), torch.tensor([21, 28, 35]).repeat_interleave(1)
    for s in shift:
        expected = multiply_shift(values, multiplier, s)
        assert torch.equal(fast.exact_multiply_shift(values, multiplier, s), expected)
    big = torch.tensor([(1 << 40) + 12345, -(1 << 40) - 777])
    assert torch.equal(fast.exact_multiply_shift(big, torch.tensor(1 << 24), torch.tensor(30)),
                       multiply_shift(big, torch.tensor(1 << 24), torch.tensor(30)))


def test_per_element_shift_and_narrow_dtype():
    values = torch.tensor([-32768, 32767, -1, 0, 12345], dtype=torch.int16)
    shifts = torch.tensor([0, 1, 5, 9, 16])
    multiplier = torch.tensor([65535, 32768, 40000, 1, 3])
    assert torch.equal(fast.exact_multiply_shift(values, multiplier, shifts),
                       multiply_shift(values, multiplier, shifts))


@pytest.mark.parametrize("denominator", [1, 2, 3, 255, 4095, 130305, (1 << 20)+7])
def test_round_divide_matches_reference_including_ties(denominator):
    values = torch.cat((_values(1 << 30), torch.arange(-3*denominator, 3*denominator+1, max(1, denominator//2))))
    d = torch.tensor(denominator)
    assert torch.equal(fast.exact_round_divide(values, d), round_divide(values, d))


def test_exact_matmul_uses_fp32_only_within_bound_and_matches_integer_result():
    generator = torch.Generator().manual_seed(1)
    a = torch.randint(-128, 128, (3, 5, 64), generator=generator)
    b = torch.randint(-128, 128, (3, 64, 7), generator=generator)
    expected = (a.unsqueeze(-1) * b.unsqueeze(1)).sum(-2)
    assert torch.equal(fast.exact_matmul(a, b).to(torch.int64), expected)
    wide = torch.randint(-(1 << 20), 1 << 20, (4, 600), generator=generator)
    w = torch.randint(-128, 128, (600, 3), generator=generator)
    before = fast.STATS["matmul_fp64"]
    assert torch.equal(fast.exact_matmul(wide, w).to(torch.int64), wide @ w)
    assert fast.STATS["matmul_fp64"] == before + 1


def test_fast_runtime_matches_original_on_tiny_artifact_full_cache_and_packed():
    original = small_artifact_runtime()
    runtime = fast.FastContractRuntime.from_tensors(original.config, original.weights, original.coefficients)
    ids = [1, 5, 6, 2, 0, 3, 6, 4]
    with torch.inference_mode():
        expected = original(input_ids=torch.tensor([ids]), attention_mask=torch.ones((1, len(ids)), dtype=torch.long))
        actual = runtime(input_ids=torch.tensor([ids]), attention_mask=torch.ones((1, len(ids)), dtype=torch.long))
        assert torch.equal(actual.logit_codes, expected.logit_codes) and actual.logit_codes.dtype == expected.logit_codes.dtype
        assert torch.equal(actual.logits, expected.logits)
        _, cached, preserved = runtime.cached_outputs(ids, 3, verify_prefix=True)
        assert preserved and torch.equal(cached, expected.logit_codes[0])
        _, rows = runtime.forward_rows(ids, [2, 5, 6])
        assert torch.equal(rows, expected.logit_codes[0, [2, 5, 6]])
        other = ids[:4] + [5, 2, 1]
        other_codes = original(input_ids=torch.tensor([other]), attention_mask=torch.ones((1, len(other)), dtype=torch.long)).logit_codes[0]
    record = {"choices": [{"input_ids": ids, "answer_start": 4}, {"input_ids": other, "answer_start": 4}]}
    packed_ids, positions, allowed, rows, spans = fast_eval.Evaluator._packing(record)
    _, codes = runtime.packed_forward(packed_ids, positions, allowed, rows)
    assert torch.equal(codes[spans[0][0]:spans[0][1]], expected.logit_codes[0, 3:len(ids)-1])
    assert torch.equal(codes[spans[1][0]:spans[1][1]], other_codes[3:len(other)-1])


def test_fast_runtime_is_a_contract_runtime_and_gate_constants_match_sources():
    assert issubclass(fast.FastContractRuntime, ContractRuntime)
    assert fast_eval.CACHE_PPL_REFERENCES == search.CACHE_PPL_REFERENCES
    assert fast_eval.SCREEN_WINDOWS == tuple(range(0, 64, 4))


def _paired_runtimes():
    oracle = small_artifact_runtime()
    runtime = fast.FastContractRuntime.from_tensors(oracle.config, oracle.weights, oracle.coefficients)
    return oracle, runtime


def test_causal_tiles_and_luts_match_original_across_two_boundaries():
    oracle, runtime = _paired_runtimes()
    ids = torch.arange(259).remainder(7).view(1, -1)
    mask = torch.ones_like(ids)
    mask[:, 67:75] = 0
    expected = oracle(input_ids=ids, attention_mask=mask)
    actual = runtime(input_ids=ids, attention_mask=mask)
    assert torch.equal(actual.logit_codes, expected.logit_codes)
    assert torch.equal(actual.logits, expected.logits)
    codes = torch.arange(-128, 128)
    assert torch.equal(runtime._silu(0, codes), oracle._silu(0, codes))
    scores = codes.view(1, 1, 1, -1).expand(1, 2, 1, -1)
    prefix = "model.layers.0.self_attn"
    allowed = torch.ones_like(scores, dtype=torch.bool)
    assert torch.equal(runtime._softmax(scores, allowed, prefix), oracle._softmax(scores, allowed, prefix))


def test_padded_trees_have_independent_positions_masks_and_answer_scores():
    oracle, runtime = _paired_runtimes()
    questions = []
    for index, size in enumerate([3, 6, 9, 4, 2]):
        prefix = [i % 7 for i in range(size)]
        choices = [{"input_ids": prefix+tail, "answer_start": size} for tail in ([4, 1], [4, 5, 6, 2])]
        questions.append({"choices": choices, "id": str(index), "label": index % 2})
    evaluator = fast_eval.Evaluator(runtime, threads=1)
    evaluator.questions = questions
    indices = list(range(len(questions)))
    for i, scores in evaluator._packed_group(indices):
        for (nll, codes), choice in zip(scores, questions[i]["choices"]):
            ids = choice["input_ids"]
            start = choice["answer_start"]
            expected = oracle(input_ids=torch.tensor([ids]))
            assert torch.equal(codes, expected.logit_codes[0, start-1:-1])
            assert nll == fast_eval.score_rows(expected.logits[0, start-1:-1], ids[start:])
    scored = evaluator.piqa(indices)
    assert scored["path"] == "packed" and scored["packed_check"]["codes_equal"]
    assert [q["id"] for q in scored["per_question"]] == [q["id"] for q in questions]
    resumed = evaluator.piqa(indices, scored["per_question"][::2])
    assert resumed["per_question"] == scored["per_question"]
    assert resumed["reused"] == 3


def test_wrong_packed_codes_force_plain_forward(monkeypatch):
    _, runtime = _paired_runtimes()
    evaluator = fast_eval.Evaluator(runtime, threads=1)
    evaluator.questions = [{"id": str(i), "label": 0, "choices": [
        {"input_ids": [1, 2, 3], "answer_start": 1}, {"input_ids": [1, 5, 6], "answer_start": 1}
    ]} for i in range(3)]
    packed = runtime.packed_batch

    def mismatch(parts):
        logits, codes = packed(parts)
        return logits, codes + 1

    monkeypatch.setattr(runtime, "packed_batch", mismatch)
    result = evaluator.piqa([0, 1, 2])
    assert result["path"] == "full" and result["questions"] == 3
    assert not result["packed_check"]["codes_equal"]


def test_batched_decode_all_logits_and_prefix_match_serial_oracle():
    oracle, runtime = _paired_runtimes()
    ids = torch.arange(3*137).remainder(7).view(3, -1)
    for prefill in [4, 129]:
        full = [oracle(input_ids=row[None]) for row in ids]
        prompts = 0
        steps = []
        for pos, logits, codes in runtime.decode_batch(ids, prefill):
            if pos == 0:
                assert torch.equal(codes, full[prompts].logit_codes[:, :prefill])
                assert torch.equal(logits, full[prompts].logits[:, :prefill])
                prompts += 1
            else:
                steps.append(pos)
                for i, expected in enumerate(full):
                    assert torch.equal(codes[i, 0], expected.logit_codes[0, pos])
                    assert torch.equal(logits[i, 0], expected.logits[0, pos])
        assert prompts == len(ids)
        assert steps == list(range(prefill, ids.shape[1]))


def test_cache_reuses_only_identical_full_forward_and_counts_every_code(monkeypatch):
    _, runtime = _paired_runtimes()
    evaluator = fast_eval.Evaluator(runtime, threads=1)
    evaluator.selection = [{"id": str(i), "input_ids": [(j+i) % 7 for j in range(512)]} for i in range(2)]
    evaluator.cases = [{**case, "id": str(i)} for i, case in enumerate(evaluator.cases[:2])]
    calls = []
    original = runtime.forward_rows

    def record(ids, *args, **kw):
        calls.append(len(ids))
        return original(ids, *args, **kw)

    monkeypatch.setattr(runtime, "forward_rows", record)
    first = evaluator.ppl([0], cache_cases=[0])
    resumed = evaluator.ppl([0, 1], first["per_window"], [0, 1])
    assert resumed["reused"] == 1
    result = evaluator.cache([0, 1])
    assert calls == [512, 512, 96, 96]
    assert len(result["runs"]) == 4
    assert result["all_prefix_preserved"] and result["all_codes_equal"]
    assert all(r["full_nll"] == r["nll"] for r in result["runs"])
    # KV64 rows scored from the full forward equal the real cached decode NLL of the same window.
    rows = {r["id"]: r for r in resumed["per_window"]}
    assert all(rows[r["id"]]["kv"][str(r["prefill"])] == r["nll"] for r in result["runs"])
    assert fast_eval.kv64(resumed["per_window"])["448"]["windows"] == 2
    assert evaluator.cache([0, 1], result["runs"])["reused"] == 4
    assert len(calls) == 4


def test_cli_loads_default_runtime_and_artifact_outside_quantize(tmp_path, monkeypatch):
    monkeypatch.chdir(tmp_path)
    calls = []

    def record(factory, mode, output, *, artifact, **kwargs):
        calls.append((factory, mode, output, artifact))

    monkeypatch.setattr(fast_eval, "evaluate", record)
    output = tmp_path / "quick.json"
    assert fast_eval.main(["--mode", "quick4", "--out", str(output)]) == 0
    assert calls == [(fast.load_fast_contract, "quick4", output, fast_eval.ARTIFACT)]
    assert fast_eval.ARTIFACT.is_file() and fast_eval.BASELINE.is_file()


def test_v12_kv64_gate_and_v1_history():
    from ptq.evaluation.selection import PIQA_MINIMUM_V11
    fp32 = {"32": {"ppl": 30., "windows": 64}, "448": {"ppl": 15., "windows": 64}}
    kv = {k: {"ppl": v["ppl"]*1.05, "windows": 64} for k, v in fp32.items()}
    ppl = fast_eval.FP32_PPL
    assert PIQA_MINIMUM_V11 == 605
    assert fast_eval.gates(ppl, 605, kv, fp32)["pass_v1_2"]
    assert not fast_eval.gates(ppl, 604, kv, fp32)["pass_v1_2"]
    worse = {**kv, "448": {"ppl": 15.*1.0501, "windows": 64}}
    gate = fast_eval.gates(ppl, 605, worse, fp32)
    assert not gate["pass_v1_2"] and gate["kv64_pass_8pct"]
    with pytest.raises(ValueError, match="64"):
        fast_eval.gates(ppl, 605, {**kv, "32": {"ppl": 1., "windows": 8}}, fp32)
    stored = fast_eval.read_json(fast_eval.FP32_KV64)["regimes"]
    assert all(stored[k]["windows"] == 64 and stored[k]["tokens"] == 4096 for k in ("32", "448"))
    cache = {k: {"ppl": v} for k, v in fast_eval.CACHE_PPL_REFERENCES.items()}
    assert search.qualification_gates(ppl, 605, cache, ppl, piqa_minimum=PIQA_MINIMUM_V11)["pass"]
    assert not search.qualification_gates(ppl, 605, cache, ppl)["pass"]


def test_digest_detects_replaced_payload_and_rejects_stale_results(tmp_path):
    from ptq.evaluation.selection import selection_digest
    artifact = tmp_path/"config.json"
    fast_eval.write_json(artifact, {"weights": "w", "coefficients": "c"})
    (tmp_path/"w").write_bytes(b"weights")
    (tmp_path/"c").write_bytes(b"before")
    identity = {"digest": selection_digest(artifact)}
    result = tmp_path/"old.json"
    fast_eval.write_json(result, {"identity": identity, "status": "complete", "heldout_used": False})
    assert fast_eval._previous(result, identity)["status"] == "complete"
    (tmp_path/"c").write_bytes(b"after")
    with pytest.raises(ValueError, match="different"):
        fast_eval._previous(result, {"digest": selection_digest(artifact)})
    fast_eval.write_json(result, {"identity": identity, "status": "running", "heldout_used": False})
    with pytest.raises(ValueError, match="completed"):
        fast_eval._previous(result, identity)


def test_early_piqa_rejection_requires_at_least_315_errors(monkeypatch):
    _, runtime = _paired_runtimes()
    evaluator = fast_eval.Evaluator(runtime, threads=1, piqa_path="full")
    evaluator.questions = [{"id": str(i), "label": int(i < 315)} for i in range(919)]
    monkeypatch.setattr(evaluator, "_piqa_scores_full", lambda record: [(1., None), (2., None)])
    assert evaluator.piqa(range(919), stop_on_fail=True)["questions"] == 315
    evaluator.questions[314]["label"] = 0
    result = evaluator.piqa(range(919), stop_on_fail=True)
    assert result["questions"] == 919 and result["correct"] == 605


def test_incremental_modes_preserve_order_and_stop_before_failed_gate(tmp_path, monkeypatch):
    import json
    from safetensors.torch import save_file

    oracle, runtime = _paired_runtimes()
    config = {**oracle.config, "weights": "w", "coefficients": "c"}
    artifact = tmp_path/"config.json"
    fast_eval.write_json(artifact, config)
    save_file(oracle.weights, str(tmp_path/"w"))
    save_file(oracle.coefficients, str(tmp_path/"c"))
    output = tmp_path/"step.json"
    args = dict(artifact=artifact, threads=1, output_json=output)
    seen = []

    def fake_forward(self, ids, rows=None):
        seen.append(ids[0])
        logits = torch.zeros((len(ids), 7))
        logits[:, 0] = -20.
        return logits, logits.short()

    monkeypatch.setattr(fast.FastContractRuntime, "forward_rows", fake_forward)
    original = fast_eval.Evaluator.__init__

    def populate(self, *a, **kw):
        original(self, *a, **kw)
        for i, row in enumerate(self.selection):
            row["input_ids"] = [i % 7] + [0]*511

    monkeypatch.setattr(fast_eval.Evaluator, "__init__", populate)
    for mode, n, reused in [("quick4", 4, 0), ("quick8", 8, 4), ("quick16", 16, 8), ("full", 64, 16)]:
        result = fast_eval.evaluate(fast.load_fast_contract, mode, reuse=output if reused else None,
                                        stop_on_fail=True, **args)
        assert result["ppl"]["windows"] == n
        assert result["ppl"]["reused"] == reused and len(seen) == n
        assert result["protocol"]["windows"] == (list(range(64)) if n == 64 else list(range(0, 4*n, 4)))
        assert "piqa" not in result and "gates" not in result
        assert json.loads(output.read_text())["status"] == ("rejected_ppl" if n == 64 else "complete")


def test_variant_can_replace_smoothing_before_first_forward():
    oracle = small_artifact_runtime()
    name = "model.layers.0.self_attn.q_proj.smooth"
    oracle.coefficients[name+".M"] = torch.tensor(32768)
    oracle.coefficients[name+".shift"] = torch.tensor(15)
    runtime = fast.FastContractRuntime.from_tensors(oracle.config, oracle.weights, oracle.coefficients)
    runtime.coefficients[name+".shift"] = torch.tensor(16)
    values = torch.tensor([2, -2, 10])
    assert torch.equal(runtime._apply(values, name), torch.tensor([1, -1, 5]))


def test_final_decode_step_is_checked_even_without_a_scored_target(monkeypatch):
    _, runtime = _paired_runtimes()
    evaluator = fast_eval.Evaluator(runtime, threads=1)
    evaluator.selection = [{"input_ids": [0, 1, 2, 3, 4, 5]}]
    original = runtime.decode_batch

    def corrupt(ids, prefill):
        for pos, logits, codes in original(ids, prefill):
            yield pos, logits, codes+1 if pos == ids.shape[1]-1 else codes

    monkeypatch.setattr(runtime, "decode_batch", corrupt)
    run, = evaluator._cache_group([{"id": "a", "selection_index": 0}],
                                  {"input_length": 6, "prefill": 3, "decode": 3})
    assert run["nll"] == run["full_nll"]
    assert not run["logit_codes_bitwise_equal"] and run["different_logit_codes"] == 7
