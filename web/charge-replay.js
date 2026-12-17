// A single continuous charge with known readings and no thermal alert.
// Voltsy compares consecutive samples. Opening above the target is not a crossing.
export function firstNudge(readings, target) {
  return readings.findIndex((level, i) => i > 0 && readings[i - 1] < target && level >= target);
}

export function connectReplay(replay) {
  const buttons = [...replay.querySelectorAll("[data-charge]")];
  const readings = buttons.map(button => Number(button.dataset.charge));
  const slider = replay.querySelector("#target");
  const play = replay.querySelector("#play");
  const text = replay.querySelector("[role=status]");
  const fill = replay.querySelector("#volt-fill");
  const percent = level => level + (replay.lang === "de" ? " %" : "%");
  let timer;
  let frame = 0;
  let nudge = -1;

  function show(index) {
    frame = index;
    const level = readings[frame];
    const state = frame === nudge ? "alert" : frame === 0 ? "start"
      : level < slider.valueAsNumber ? "below" : nudge < 0 ? "high" : "held";
    replay.dataset.state = state;
    fill.setAttribute("y", 40 + (100 - level));
    buttons.forEach((button, i) => button.setAttribute("aria-pressed", String(i === frame)));
    text.querySelector("b").textContent = percent(level);
    text.querySelector("span").textContent = text.dataset[state]
      .replace("{previous}", frame ? percent(readings[frame - 1]) : "")
      .replace("{target}", percent(slider.valueAsNumber));
  }

  function stop() {
    clearTimeout(timer);
    timer = undefined;
    play.textContent = play.dataset.replay;
  }

  function step() {
    if (frame === readings.length - 1) return stop();
    timer = setTimeout(() => {
      show(frame + 1);
      step();
    }, 1600);
  }

  function setTarget() {
    stop();
    const target = slider.valueAsNumber;
    const label = percent(target);
    slider.setAttribute("aria-valuetext", label);
    replay.querySelector("#chosen").textContent = label;
    nudge = firstNudge(readings, target);
    buttons.forEach((button, i) => button.classList.toggle("nudge", i === nudge));
    show(nudge >= 0 ? nudge : readings.length - 1);
  }

  slider.addEventListener("input", setTarget);
  buttons.forEach((button, i) => button.addEventListener("click", () => {
    stop();
    show(i);
  }));
  play.addEventListener("click", () => {
    if (timer !== undefined) return stop();
    show(0);
    play.textContent = play.dataset.stop;
    step();
  });
  replay.ownerDocument.addEventListener("visibilitychange", () => {
    if (replay.ownerDocument.hidden) stop();
  });
  setTarget();
  replay.querySelector("fieldset").hidden = false;
}

if (typeof document !== "undefined") connectReplay(document.getElementById("replay"));
