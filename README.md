# axi2fifo

Converts a restricted AXI4 slave interface to a custom FIFO interface. An AXI master fills
the FIFO input fields, pushes them, pops, and reads the FIFO outputs and status flags.

## Layout

```
hw/axi2fifo.sv          the module
target/Makefile         build and simulation
target/test_bench/      test bench
Bender.yml              source file list
```

## Usage

Requires Verilator (tested with 5.020), Bender and, for waveforms, GTKWave.
Run from `target/`:

```sh
make verilator        # build into work_verilator/
make run-verilator    # simulate in sim_verilator/
make gtkwave          # open the waveform
make clean-verilator  # remove both folders
```

Options: `SEED=<n>` (default 1), `WAVEFORM=fst|vcd` (set it on every command of a run).

## Register map

A write to an address and a read from it are different things: writes set the FIFO *inputs*,
reads return the FIFO *outputs*.

| Address | Name | Write | Read |
|---|---|---|---|
| 0x00 | SIZE | `ctrl_size` = `wdata[3:0]` | `fifo_size` |
| 0x04 | CTX | `ctrl_ctx_idx` = `wdata[1:0]` | `fifo_ctx_idx` |
| 0x08 | ENC | `ctrl_encrypt` = `wdata[0]` | `fifo_encrypt` |
| 0x0C | TYPE | `ctrl_type` = `wdata[1:0]` | `fifo_type` |
| 0x10 - 0x1C | DATA0 - DATA3 | `ctrl_data`, 32 bits each, DATA0 lowest | `fifo_data` |
| 0x20 | PUSH | pushes (data ignored) | 0 |
| 0x24 | POP | ignored | pops, returns 0 |
| 0x28 | ALMOST_FULL | ignored | `I_almost_full` |
| 0x2C | FULL | ignored | `I_full` |
| 0x30 | ALMOST_EMPTY | ignored | `I_almost_empty` |
| 0x34 | EMPTY | ignored | `I_empty` |
| others | | ignored | 0 |

The widths are those of the default parameters.

## Bus behaviour

- One write and one read may be open at the same time, but never two of either.
- Bursts are 1 to 16 beats. The address advances by 4 on each beat.
- `wlast` ends a write burst. `awlen` and `wstrb` are ignored: only full-strobe writes are supported.
- Unaligned and narrow transfers are not supported.
- Every response is OKAY, including unmapped addresses and a pop from an empty FIFO.
- Write data is accepted only after its address, and not while `I_full` is high. This stalls
  writes to **every** register, not only PUSH.
- A pop happens only when a read burst *starts* at POP and `I_empty` is low. FIFO data appears
  one cycle later, so read it with a following transaction.
- `rdata` is registered. It holds the value sampled when the beat was loaded, even if the FIFO
  signals change while the master stalls.
- Reset (`rst`) is asynchronous and active high.

## Test bench

The test bench checks the AXI bus behaviour. It has **no FIFO model**: it drives the FIFO
flags and outputs itself, with random data that differs from what was written, so a read
that echoes a written value fails.

| File | Content |
|---|---|
| `tb.sv` | Clock, signals, the module, `check` tasks, timeout, waveform dump |
| `axi_master.svh` | AXI master tasks: single and burst, with optional random delays |
| `protocol_checks.svh` | Checks that run on every clock edge |
| `tests.svh` | Main test cases and the run order |
| `tests_corner.svh` | Corner cases |
| `model/cus_fifo.sv` | Empty stub for a future FIFO model, not used |

### Always-on checks

| Area | Guarantee |
|---|---|
| Hold | `bvalid`, `bid`, `bresp` do not change until `bready` |
| Hold | `rvalid`, `rdata`, `rid`, `rresp`, `rlast` do not change until `rready` |
| Order | `bvalid` only after `wlast`; `rvalid` only after a read address |
| One at a time | `awready` and `arready` stay low while a transaction of that kind is open |
| Write data | `wready` is low when no write address is open |
| FIFO | No `ctrl_push` while `I_full`; no `ctrl_pop` while `I_empty` |

Every transaction also checks `bid`/`rid`, the response code, `rlast` position and beat count.

### Test cases: `tests.svh`

| Task | What it checks |
|---|---|
| `test_reset_values` | FIFO inputs are zero and valids low after reset |
| `test_register_writes` | Each writable register, random values and delays |
| `test_register_reads` | Every address except POP, plus an unmapped one |
| `test_read_bursts` | Every burst length from 1 to 16, with and without stalls |
| `test_write_burst_and_push` | One burst fills all fields and pushes once |
| `test_full_stalls_write` | A full FIFO stalls the write; one push after it clears |
| `test_pop` | One pop per POP read; none when empty or when a burst only crosses POP |
| `test_ignored_writes` | Writes to read-only and unmapped addresses change nothing |
| `test_single_outstanding` | A second address waits for the first transaction |
| `test_concurrent_read_write` | Reads and writes overlap without disturbing each other |
| `test_status_change_during_stall` | `rdata` holds when a flag changes |
| `test_reset_during_transfer` | Reset mid-burst, then normal operation |

### Test cases: `tests_corner.svh`

| Task | What it checks |
|---|---|
| `test_w_before_aw` | Write data valid before the address is still written |
| `test_ready_before_valid` | `bready` and `rready` high ahead of the response |
| `test_long_response_stall` | Responses survive 50 cycles without ready |
| `test_full_in_middle_of_burst` | A burst pauses on full and resumes intact |
| `test_flags_block_only_their_side` | Full does not block reads; empty does not block pushes |
| `test_back_to_back_push_pop` | 8 pushes carry the right fields; 8 pops |
| `test_read_burst_edges` | A burst starting at POP; a burst past the last register |
| `test_data_change_mid_burst` | The stalled beat holds; later beats see new data |
| `test_rdata_load_condition` | `rdata` loads on the first and next beat and holds while stalled, per address |
| `test_reset_with_responses_pending` | Reset drops pending responses |

### Failures

A failed check prints `FAIL <name> at <time>: got ..., want ...`. The run continues to the
end, then stops with a non-zero exit code. The output is also saved in
`sim_verilator/tb.log`. A hung handshake ends with a timeout.

After a failed build, `make run-verilator` alone runs the previous binary. Use:

```sh
make verilator && make run-verilator
```

### Adding a test

1. Add a `task automatic test_<name>();` to `tests_corner.svh` or `tests.svh`.
2. Use the tasks in `axi_master.svh` and compare with `check` or `check_count`.
3. Call it from `run_corner_tests` or `run_all_tests`.
4. Leave the FIFO flags cleared (`clear_status`) for the next test.

New source files (not `.svh` includes) must also be listed in `Bender.yml`.

## Not covered

- Behaviour with a real FIFO, including data timing after a pop
- Parameter values other than the defaults
- Toggle coverage. Line and branch coverage of `axi2fifo.sv` was 51/51 points when measured
  on 2026-12-25; the Makefile has no coverage target.
