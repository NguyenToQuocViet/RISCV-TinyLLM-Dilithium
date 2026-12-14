import pytest
import torch

from ptq.calibration.fake_quant import smooth_scale
from ptq.experiments.shared_smooth import shared_group_scale


def test_shared_scale_uses_max_over_stacked_weights():
    x_max = torch.tensor([4.0, 1.0, 9.0, 0.0])
    wq = torch.tensor([[1.0, -2.0, 0.5, 3.0], [0.1, 0.1, 0.1, 0.1]])
    wk = torch.tensor([[0.5, 1.0, -4.0, 2.0]])
    scale = shared_group_scale([x_max, x_max.clone()], [wq, wk], 0.5)
    w_max = torch.tensor([1.0, 2.0, 4.0, 3.0])
    assert torch.equal(scale, smooth_scale(x_max, w_max, 0.5))
    assert scale[3] == 1.0  # kênh không có tín hiệu activation giữ scale 1


def test_single_member_group_matches_per_linear_scale():
    x_max = torch.tensor([2.0, 8.0])
    w = torch.tensor([[1.0, 2.0], [-3.0, 0.5]])
    assert torch.equal(shared_group_scale([x_max], [w], 0.5), smooth_scale(x_max, w.abs().amax(0), 0.5))


def test_rejects_different_activation_statistics():
    with pytest.raises(ValueError):
        shared_group_scale([torch.tensor([1.0]), torch.tensor([2.0])], [torch.ones(1, 1)] * 2, 0.5)


def test_shared_campaign_never_qualifies_a_stale_full_result():
    from argparse import Namespace
    from ptq.experiments.shared_smooth import SharedCampaign

    campaign = SharedCampaign.__new__(SharedCampaign)
    campaign.args = Namespace(fold=True)
    campaign.digest = "new"
    campaign.report = {"full_result_fold": {"digest": "old", "full_ppl": {"status": "complete"}}}
    with pytest.raises(RuntimeError, match="artifact"):
        campaign.run_qualify()


@pytest.mark.parametrize("fold, threshold", [(True, 605), (False, 607)])
def test_shared_campaign_uses_versioned_piqa_threshold(fold, threshold):
    from argparse import Namespace
    from ptq.experiments.shared_smooth import SharedCampaign

    campaign = SharedCampaign.__new__(SharedCampaign)
    campaign.args = Namespace(fold=fold)
    campaign.digest = "current"
    campaign.reference = {"ppl": {"ppl": 1.0}}
    full = {"ppl": 1.0, "windows": 64, "tokens": 32704, "status": "complete"}
    campaign.report = {
        campaign.key("full_result"): {"digest": campaign.digest, "full_ppl": full},
        campaign.key("qualification"): {"greedy": [{"generated_ids": []}]*2, "reload": {"status": "passed"}},
    }
    campaign.runtime = lambda: None
    campaign.questions = campaign.selection = campaign.cases = []
    campaign.piqa = lambda *args: {"correct": 605, "questions": 919, "choices": 1838}
    campaign.cache = lambda *args: {
        "regimes": {"32": {"ppl": 1.}, "448": {"ppl": 1.}},
        "runs": [{"logit_codes_bitwise_equal": True, "cache_prefix_preserved": True}]*16,
    }
    campaign.save = lambda: None
    campaign.run_qualify()
    gates = campaign.report[campaign.key("qualification")]["gates"]
    assert gates["piqa"]["minimum_correct"] == threshold
    assert gates["pass"] is fold


@pytest.mark.parametrize("argv", [["--fold", "full"], ["--fold", "qualify"], ["verify"]])
def test_v13_fold_artifact_uses_fast_gate_and_verify(argv):
    from ptq.experiments.shared_smooth import main
    with pytest.raises(SystemExit):
        main(argv)
