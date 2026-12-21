"""Stop a batch on the first TRNSYS fatal: the third deck divides by zero at hour 500."""

from pathlib import Path

from trnrun import SimulationManager, SimulationSettings

HERE = Path(__file__).resolve().parent
MASTER_DCK = HERE.parents[2] / "decks" / "slow_wo_plot_w_tracking.dck"
SETTINGS = SimulationSettings(trnexe_path=r"C:\TRNSYS18\Exe\TrnEXE64.exe", watch_tmp=True)
# GT(500, TIME) is 1 before hour 500, then 0.
DIVIDE_BY_ZERO = "\nEQUATIONS 1\nBoom = 1 / GT(500, TIME)\n\nEND"

runs = HERE / "runs"
runs.mkdir(exist_ok=True)
master = MASTER_DCK.read_text(encoding="utf-8")

with SimulationManager(workers=3, stop_on_error=True) as manager:
    for i in range(1, 7):
        deck = runs / f"stop_on_error_{i:03d}.dck"
        text = master.replace("\nEND", DIVIDE_BY_ZERO) if i == 3 else master
        _ = deck.write_text(text, encoding="utf-8")
        _ = manager.add(deck, SETTINGS)
    manager.wait()  # Raises SimulationError with the fatal log, after cancelling the other decks.
