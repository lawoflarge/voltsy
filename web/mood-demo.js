// Match VoltStateMapper for known readings. The slider supplies exact percentages.
export function mood(level, state = "unplugged", lowPower = false, hot = false, minutesAtFull = 0) {
  if (hot) return "Overheating";
  if (state === "charging") return "Charging";
  if (state === "full") return minutesAtFull >= 60 ? "Overcharged" : "Energetic";
  if (level <= 0.10) return "Critical";
  if (lowPower) return "Zen";
  if (level <= 0.30) return "Tired";
  return level < 0.80 ? "Content" : "Energetic";
}

function connectDemo(demo) {
  const charge = demo.querySelector("#sample-charge");
  const state = demo.querySelector("#sample-state");
  const power = demo.querySelector("#sample-power");
  const heat = demo.querySelector("#sample-heat");
  const result = demo.querySelector("[role=status]");
  let lastLevel = charge.value;

  function show() {
    const full = state.value === "full" || state.value === "full-hour";
    if (!charge.disabled) lastLevel = charge.value;
    charge.value = full ? "100" : lastLevel;
    charge.disabled = full;
    charge.setAttribute("aria-valuetext", charge.value + "%");
    const name = mood(charge.valueAsNumber / 100, full ? "full" : state.value,
      power.checked, heat.checked, state.value === "full-hour" ? 60 : 0);
    demo.dataset.mood = name;
    result.textContent = name + " · " + charge.value + "%";
  }

  demo.addEventListener("input", show);
  show();
  demo.hidden = false;
}

if (typeof document !== "undefined") connectDemo(document.getElementById("mood-demo"));
