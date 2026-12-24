# axi2fifo

Converts a restricted AXI4 slave interface to a custom FIFO interface.

## Layout

- `hw/`: RTL sources
- `target/`: `Makefile` and `test_bench/`
- `Bender.yml`: source file list

## Usage

Requires Verilator, Bender and, for waveforms, GTKWave. Run from `target/`:

```sh
make verilator        # build into work_verilator/
make run-verilator    # simulate in sim_verilator/
make gtkwave          # open the waveform
make clean-verilator  # remove both folders
```

Options: `SEED=<n>`, `WAVEFORM=fst|vcd`.
