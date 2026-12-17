#------------------------------------------------------------------------------
# Module      : target_router_cocotb
# Description : Directed request, response and CI payload routing checks.
# Author      : Viet Nguyen To Quoc
# Date        : 2026-12-10
#------------------------------------------------------------------------------

import cocotb
from cocotb.triggers import Timer


async def drive(dut, **inputs):
    for name, value in inputs.items():
        getattr(dut, name).value = value
    await Timer(1, unit="ns")


def check(dut, **expected):
    for name, value in expected.items():
        got = int(getattr(dut, name).value)
        assert got == value, (
            f"{name}: expected 0x{value:X}, got 0x{got:X}; "
            f"ci={dut.ci.value}, ctrl_req={dut.ctrl_req.value}"
        )


async def drive_idle(dut):
    await drive(
        dut, ctrl_req=0, ci=0, ci_funct3=0, ci_funct7=0,
        ex_result=0, store_data=0,
        data_gnt=0, data_rvalid=0, data_rdata=0,
        dil_gnt=0, dil_rvalid=0, dil_status=0,
    )


@cocotb.test()
async def test_request_route(dut):
    # Spec section 6, route table: ci picks the port that gets ctrl_req.
    await drive_idle(dut)

    # ctrl_req, ci, expected data_req, expected dil_req
    vectors = [
        (0, 0, 0, 0),
        (1, 0, 1, 0),
        (0, 1, 0, 0),
        (1, 1, 0, 1),
    ]
    for ctrl_req, ci, data_req, dil_req in vectors:
        await drive(dut, ctrl_req=ctrl_req, ci=ci)
        check(dut, data_req=data_req, dil_req=dil_req)


@cocotb.test()
async def test_response_route(dut):
    # Spec section 6 and TR-D2: the handshake follows ci alone, not ctrl_req.
    await drive_idle(dut)

    # Two distinct port states, so a wrong selection shows on every output.
    await drive(
        dut, data_gnt=1, data_rvalid=0, data_rdata=0xDA7A0001,
        dil_gnt=0, dil_rvalid=1, dil_status=0x00000003,
    )

    # ci, ctrl_req, expected ctrl_gnt, ctrl_rvalid, ctrl_rdata
    vectors = [
        (0, 1, 1, 0, 0xDA7A0001),   # load or store waits for grant
        (0, 0, 1, 0, 0xDA7A0001),   # load or store waits for response
        (1, 1, 0, 1, 0x00000003),   # CI waits for grant
        (1, 0, 0, 1, 0x00000003),   # CI waits for response, after grant
    ]
    for ci, ctrl_req, gnt, rvalid, rdata in vectors:
        await drive(dut, ci=ci, ctrl_req=ctrl_req)
        check(dut, ctrl_gnt=gnt, ctrl_rvalid=rvalid, ctrl_rdata=rdata)

    # A response on the port not selected never reaches the controller.
    await drive(
        dut, ci=0, ctrl_req=0,
        data_gnt=0, data_rvalid=0, dil_gnt=0, dil_rvalid=1,
    )
    check(dut, ctrl_gnt=0, ctrl_rvalid=0)

    await drive(dut, ci=1, data_rvalid=1, dil_rvalid=0)
    check(dut, ctrl_gnt=0, ctrl_rvalid=0)


@cocotb.test()
async def test_ci_payload(dut):
    # Spec section 6 payload table and TR-D4: EX/MEM fields pass ungated.
    await drive_idle(dut)

    # ADD example of the extension section 4.3: A 0x03, B 0x85, dst 0x86.
    # The low bits of rs1_val must stay, so no request formatter in the path.
    await drive(
        dut, ci=1, ctrl_req=0, ci_funct7=0b0000000, ci_funct3=0b100,
        ex_result=0x00008503, store_data=0x00000086,
    )
    check(
        dut, dil_group=0b0000000, dil_op=0b100,
        dil_src=0x00008503, dil_dst=0x00000086,
    )

    # SHAKE group and high bits: catches a narrow field or a lost bit 31.
    await drive(
        dut, ci=1, ctrl_req=0, ci_funct7=0b0000001, ci_funct3=0b111,
        ex_result=0xFFFFFFFF, store_data=0x80000001,
    )
    check(
        dut, dil_group=0b0000001, dil_op=0b111,
        dil_src=0xFFFFFFFF, dil_dst=0x80000001,
    )

    # The payload is not gated by ci either.
    await drive(dut, ci=0)
    check(
        dut, dil_group=0b0000001, dil_op=0b111,
        dil_src=0xFFFFFFFF, dil_dst=0x80000001,
    )
