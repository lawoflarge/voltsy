// Two unplugged readings can span at most one gap in Voltsy's discharge engine.
export function estimate(before, current, elapsed) {
  const whole = (text, min, max) => /^[0-9]{1,3}$/.test(text) && Number(text) >= min && Number(text) <= max;
  if (!whole(before, 1, 100)) {
    return { field: "before", message: "Gib den ersten Akkustand als ganze Zahl von 1 bis 100 ein." };
  }
  if (!whole(current, 1, 100)) {
    return { field: "current", message: "Gib den aktuellen Akkustand als ganze Zahl von 1 bis 100 ein." };
  }
  if (!whole(elapsed, 5, 30)) {
    return { field: "elapsed", message: "Gib einen Abstand von 5 bis 30 ganzen Minuten ein." };
  }
  const level = Number(current);
  const drop = Number(before) - level;
  if (drop === 0) {
    return { field: "current", message: "Der Akkustand ist gleich geblieben. Miss erneut, sobald er gesunken ist." };
  }
  if (drop < 0) {
    return { field: "current", message: "Der zweite Wert ist höher. Prüfe die Reihenfolge oder miss noch einmal ohne zu laden." };
  }

  const minutesTo = target => Math.max(1, Math.round((level - target) * Number(elapsed) / drop));
  return { level, empty: minutesTo(0), reserve: level > 15 ? minutesTo(15) : null };
}

export function duration(minutes) {
  const hours = Math.floor(minutes / 60);
  const rest = minutes % 60;
  return [hours && hours + " Std.", rest && rest + " Min."].filter(Boolean).join(" ");
}

function connectCalculator(tool) {
  const controls = tool.querySelector("fieldset");
  const inputs = [...controls.querySelectorAll("input")];
  const toggle = tool.querySelector("button");
  const mode = tool.querySelector("#mode");
  const times = tool.querySelector("#times");
  const message = tool.querySelector("#feedback");
  let example = inputs.every(input => input.value === input.defaultValue);

  function render() {
    mode.textContent = example ? "Rechenbeispiel" : "Deine Werte";
    toggle.textContent = example ? "Eigene Werte eingeben" : "Beispiel laden";
    const values = inputs.map(input => input.value.trim());
    const result = values.includes("")
      ? { message: "Trage beide Akkustände und den Zeitabstand ein." }
      : estimate(...values);

    for (const input of inputs) {
      input.setAttribute("aria-invalid", String(input.id === result.field));
    }
    times.hidden = Boolean(result.message);
    message.hidden = !result.message;
    message.textContent = result.message ?? "";
    if (result.message) return;

    tool.querySelector("#empty").textContent = duration(result.empty);
    tool.querySelector("#reserve").textContent = result.reserve === null
      ? "Schon erreicht" : duration(result.reserve);
    times.style.setProperty("--current", result.level + "%");
  }

  toggle.addEventListener("click", () => {
    example = !example;
    for (const input of inputs) input.value = example ? input.defaultValue : "";
    render();
    if (!example) inputs[0].focus();
  });
  controls.addEventListener("input", () => {
    example = false;
    render();
  });
  controls.disabled = false;
  render();
}

if (typeof document !== "undefined") {
  const tool = document.querySelector("#laufzeit");
  if (tool) connectCalculator(tool);
}
