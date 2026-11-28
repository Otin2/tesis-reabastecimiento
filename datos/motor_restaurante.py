"""Datos sintéticos del restaurante del caso (menú S/ 14, lunes a sábado) y evaluación del motor
de reabastecimiento. Parámetros informados por la propietaria: precio del menú, menús por día (35-50),
carta de entradas y segundos, rotación, 200 g de arroz por plato, tallarín de 400 g servido (≈180 g de fideo crudo), precios de compra,
compra semanal de abarrotes y verduras, pollo y carnes cada 2 días (duran ~2 días).
Referenciales (supuestos del autor): gramos de proteína y demás insumos por plato, factor por día.
Reproducible: semilla fija. Uso: python3 motor_restaurante.py <carpeta_salida>
"""
import json, math, sys, os, warnings
import numpy as np
import pandas as pd
from statsmodels.tsa.holtwinters import SimpleExpSmoothing, ExponentialSmoothing
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

warnings.filterwarnings("ignore")
OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(2026)
PRECIO_MENU = 14

# Los diccionarios INSUMOS, SEGUNDOS y ENTRADAS (y A) viven en datos/caso.py: así se pueden usar
# sin ejecutar este archivo (que corre simulaciones y escribe archivos).
from caso import INSUMOS, A, SEGUNDOS, ENTRADAS  # noqa: E402
GRUPO_ENT = [list(ENTRADAS)[:5], list(ENTRADAS)[5:]]
FACTOR = {0: 0.90, 1: 0.95, 2: 1.00, 3: 1.00, 4: 1.08, 5: 1.12}  # lunes..sábado (referencial)
BASE = 41.0

fechas = [d for d in pd.date_range("2026-05-04", "2026-10-31", freq="D") if d.dayofweek < 6]
N = len(fechas)
nombres_seg = list(SEGUNDOS)
peso = np.array([SEGUNDOS[s][0] for s in nombres_seg])
plan, filas, menus_dia = [], [], []
ayer = set()
for i, f in enumerate(fechas):
    disp = [k for k, s in enumerate(nombres_seg) if s not in ayer]           # no repite del día anterior
    p = peso[disp] / peso[disp].sum()
    hoy_idx = rng.choice(disp, size=5, replace=False, p=p)
    hoy = [nombres_seg[k] for k in hoy_idx]
    ent = GRUPO_ENT[(f.isocalendar().week) % 2]                               # 5 entradas, alterna cada semana
    plan.append({"fecha": str(f.date()), "segundos": hoy, "entradas": ent})
    lam = BASE * FACTOR[f.dayofweek] * (1 + 0.0006 * i)
    n = int(np.clip(rng.poisson(lam), 30, 55))
    menus_dia.append(n)
    w = np.array([SEGUNDOS[s][0] for s in hoy]); w = w / w.sum()
    for s, c in zip(hoy, rng.multinomial(n, w)):
        filas.append((f, "segundo", s, int(c)))
    for e, c in zip(ent, rng.multinomial(n, [0.2] * 5)):
        filas.append((f, "entrada", e, int(c)))
ventas = pd.DataFrame(filas, columns=["fecha", "tipo", "plato", "cantidad"])
ventas.to_csv(f"{OUT}/ventas_sinteticas.csv", index=False)
json.dump(plan, open(f"{OUT}/plan_menu.json", "w"), ensure_ascii=False, indent=0)
menus = pd.Series(menus_dia, index=fechas)


def receta_de(plato):
    return SEGUNDOS[plato][1] if plato in SEGUNDOS else ENTRADAS[plato]


cons = pd.DataFrame(0.0, index=fechas, columns=list(INSUMOS))
for _, r in ventas.iterrows():
    for ins, q in receta_de(r.plato).items():
        cons.at[r.fecha, ins] += q * r.cantidad
cons.to_csv(f"{OUT}/consumo_diario_insumos.csv")

# ------------- Evaluación del pronóstico (consumo semanal = decisión de compra) -------------
P = 6            # días operativos por semana
H = 4 * P        # prueba: últimas 4 semanas
origenes = [N - H + P * k for k in range(4)]


def hw(y, h):
    return np.asarray(ExponentialSmoothing(y, trend=None, seasonal="add", seasonal_periods=P,
                                           initialization_method="estimated").fit().forecast(h))


def f_pm(ins, o, h):  return np.repeat(cons[ins].values[o - 4 * P:o].mean(), h)
def f_ses(ins, o, h): return np.asarray(SimpleExpSmoothing(cons[ins].values[:o], initialization_method="estimated").fit().forecast(h))
def f_hw(ins, o, h):  return hw(cons[ins].values[:o], h)


def f_menu(ins, o, h):
    """Pronostica los menús del día con Holt-Winters y los convierte a insumos con el menú planificado."""
    tot = hw(menus.values[:o], h)
    out = np.zeros(h)
    for k in range(h):
        d = plan[o + k]
        w = np.array([SEGUNDOS[s][0] for s in d["segundos"]]); w = w / w.sum()
        out[k] = sum(tot[k] * wi * SEGUNDOS[s][1].get(ins, 0) for s, wi in zip(d["segundos"], w))
        out[k] += sum(tot[k] * 0.2 * ENTRADAS[e].get(ins, 0) for e in d["entradas"])
    return out


MODELOS = {"Promedio móvil (4 sem.)": f_pm, "Suavizado exponencial simple": f_ses,
           "Holt-Winters por insumo": f_hw, "Holt-Winters de menús + menú planificado": f_menu}
mape = {m: {} for m in MODELOS}; mae = {m: {} for m in MODELOS}
pred_pollo = {m: [] for m in MODELOS}
for ins in INSUMOS:
    y = cons[ins].values
    for m, fn in MODELOS.items():
        ape, ae = [], []
        for o in origenes:
            fc = fn(ins, o, P)
            real_sem, fc_sem = y[o:o + P].sum(), fc.sum()
            ae.append(abs(real_sem - fc_sem))
            if real_sem > 0: ape.append(abs(real_sem - fc_sem) / real_sem)
            if ins == "Pollo": pred_pollo[m] += list(fc)
        mape[m][ins] = 100 * float(np.mean(ape)) if ape else float('nan'); mae[m][ins] = float(np.mean(ae))
tabla_mape = pd.DataFrame(mape); tabla_mae = pd.DataFrame(mae)
resumen_modelos = {m: {"MAPE_prom": float(tabla_mape[m].mean(skipna=True)), "MAE_prom": float(tabla_mae[m].mean()),
                       "insumos_mape_menor_20": int((tabla_mape[m] < 20).sum())} for m in MODELOS}

# ------------- Simulación de 4 semanas con vida útil (FIFO) -------------
Z = 1.65


def simular(politica, z_perecible=Z):
    res = {}
    tot_q = tot_dem = tot_insat = tot_merma_s = 0.0; quiebres = 0; inv_val = np.zeros(H)
    for ins, (u, precio, R, vida, pres) in INSUMOS.items():
        costo = precio / (1000 if u != "unid" else 1)
        y = cons[ins].values
        o0 = N - H
        lotes = []                                  # [cantidad, día de vencimiento]
        compra_fija = y[o0 - 4 * P:o0].mean() * R
        qd = 0; insat = 0.0; merma = 0.0
        for t in range(H):
            dia = o0 + t
            if t % R == 0:                          # día de compra (llega en la mañana)
                if politica == "fija":
                    if vida:  # perecible: compra para el menú que va a cocinar, con los menús promedio
                        q = sum(f_menu_insample(ins, dia + k)[0] for k in range(min(R, N - dia)))
                    else:
                        q = compra_fija
                else:
                    if ins in SEGUNDOS_INS_MENU:
                        fc = f_menu(ins, dia, min(R, N - dia))
                        resid = y[dia - 4 * P:dia] - f_menu_hist(ins, dia)
                    else:
                        fc = hw(y[:dia], R); resid = y[dia - 4 * P:dia] - y[dia - 4 * P:dia].mean()
                    stock = sum(l[0] for l in lotes)
                    z = z_perecible if vida else Z
                    q = 0.0 if fc.sum() <= 0 else max(0.0, fc.sum() + z * np.std(resid, ddof=1) * math.sqrt(R) - stock)
                q = math.ceil(q / pres) * pres
                if q > 0: lotes.append([q, dia + vida if vida else 10 ** 9])
            d = y[dia]; tot_dem += d
            for l in lotes:                         # consumo FIFO
                tomar = min(l[0], d); l[0] -= tomar; d -= tomar
            if d > 1e-9: qd += 1; insat += d
            nuevos = []
            for l in lotes:                         # merma de lo vencido al cierre
                if l[1] <= dia + 1 and l[0] > 0: merma += l[0]
                elif l[0] > 0: nuevos.append(l)
            lotes = nuevos
            inv_val[t] += sum(l[0] for l in lotes) * costo
        quiebres += qd; tot_insat += insat; tot_merma_s += merma * costo
        res[ins] = {"dias_quiebre": qd, "insat_pct": 100 * insat / y[o0:].sum(), "merma_soles": merma * costo}
    return {"insumo_dias_quiebre": quiebres, "demanda_insatisfecha_pct": 100 * tot_insat / tot_dem,
            "merma_soles": tot_merma_s, "inventario_prom_soles": float(inv_val.mean()), "detalle": res}


SEGUNDOS_INS_MENU = set(INSUMOS)  # el agente usa el menú planificado para todos los insumos


def f_menu_hist(ins, o):
    return np.concatenate([f_menu_insample(ins, o - 4 * P + k) for k in range(4 * P)])


def f_menu_insample(ins, dia):
    d = plan[dia]; tot = menus.values[dia - 4 * P:dia].mean()
    w = np.array([SEGUNDOS[s][0] for s in d["segundos"]]); w = w / w.sum()
    v = sum(tot * wi * SEGUNDOS[s][1].get(ins, 0) for s, wi in zip(d["segundos"], w))
    v += sum(tot * 0.2 * ENTRADAS[e].get(ins, 0) for e in d["entradas"])
    return np.array([v])


sim = {"empirica": simular("fija"), "agente": simular("agente"), "agente_z05": simular("agente", 0.5)}

# ------------- Pedido de ejemplo (inicio de la semana de prueba) -------------
o0 = N - H
pedido = []
for ins, (u, precio, R, vida, pres) in INSUMOS.items():
    fc = f_menu(ins, o0, R)
    sd = np.std(cons[ins].values[o0 - 4 * P:o0] - f_menu_hist(ins, o0), ddof=1)
    ss = Z * sd * math.sqrt(R)
    q = 0 if fc.sum() <= 0 else math.ceil((fc.sum() + ss) / pres) * pres
    div = 1 if u == "unid" else 1000
    pedido.append({"insumo": ins, "unidad": {"g": "kg", "ml": "L", "unid": "unid"}[u], "cada": R,
                   "demanda_periodo": fc.sum() / div, "ss": ss / div, "comprar": q / div, "costo": q / div * precio})

# ------------- Gráficos -------------
plt.rcParams.update({"font.family": "DejaVu Serif", "font.size": 10})
cols = ["#B8BEC6", "#7FA7C9", "#5B8DB8", "#118B6B"]
fig, ax = plt.subplots(figsize=(8, 4.2)); xs = np.arange(len(INSUMOS)); w = 0.2
for k, (m, c) in enumerate(zip(MODELOS, cols)):
    vals = tabla_mape[m].values
    ax.bar(xs + (k - 1.5) * w, np.minimum(vals, 120), w, label=m, color=c)
    for x, v in zip(xs + (k - 1.5) * w, vals):
        if v > 120: ax.text(x, 121, f"{v:.0f}", ha="center", va="bottom", fontsize=6, rotation=90)
ax.set_ylim(0, 150); ax.axhline(20, color="#CC2929", ls="--", lw=1); ax.text(-0.6, 22, "Meta 20 %", color="#CC2929", fontsize=8)
ax.set_xticks(xs); ax.set_xticklabels(list(INSUMOS), rotation=40, ha="right"); ax.set_ylabel("MAPE semanal (%)")
ax.legend(fontsize=7.5, frameon=False, loc="upper left", bbox_to_anchor=(0.0, 1.0), ncol=2); ax.spines[["top", "right"]].set_visible(False)
fig.tight_layout(); fig.savefig(f"{OUT}/fig_mape.png", dpi=200); plt.close(fig)

fig, ax = plt.subplots(figsize=(8, 3.6)); dte = fechas[N - H:]
ax.plot(dte, cons["Pollo"].values[N - H:] / 1000, color="#191D26", marker="o", ms=3, lw=1.2, label="Consumo (sintético)")
ax.plot(dte, np.array(pred_pollo["Holt-Winters de menús + menú planificado"]) / 1000, color="#118B6B", lw=1.6, label="Menús + menú planificado")
ax.plot(dte, np.array(pred_pollo["Promedio móvil (4 sem.)"]) / 1000, color="#9AA3AE", lw=1.4, ls="--", label="Promedio móvil")
ax.set_ylabel("Pollo (kg/día)"); ax.legend(fontsize=8, frameon=False); ax.spines[["top", "right"]].set_visible(False)
fig.autofmt_xdate(); fig.tight_layout(); fig.savefig(f"{OUT}/fig_pollo.png", dpi=200); plt.close(fig)

fig, ax = plt.subplots(figsize=(8, 3.2))
ax.plot(fechas, menus.values, color="#118B6B", lw=1); ax.axhline(70, color="#B86605", ls=":", lw=1)
ax.text(fechas[2], 67, "Meta de la propietaria: 70 menús", fontsize=8, color="#B86605")
ax.set_ylabel("Menús vendidos por día"); ax.set_ylim(25, 75); ax.spines[["top", "right"]].set_visible(False)
fig.autofmt_xdate(); fig.tight_layout(); fig.savefig(f"{OUT}/fig_ventas.png", dpi=200); plt.close(fig)

seg = ventas[ventas.tipo == "segundo"].groupby("plato").cantidad.sum().sort_values(ascending=False)
dow = menus.groupby(menus.index.dayofweek).mean()
out = {
    "dias": N, "periodo": [str(fechas[0].date()), str(fechas[-1].date())],
    "train": [str(fechas[0].date()), str(fechas[N - H - 1].date())], "test": [str(fechas[N - H].date()), str(fechas[-1].date())],
    "menus_total": int(menus.sum()), "ventas_soles": float(menus.sum() * PRECIO_MENU), "menus_dia_prom": float(menus.mean()),
    "menus_min": int(menus.min()), "menus_max": int(menus.max()), "menus_por_dia_semana": {int(k): float(v) for k, v in dow.items()},
    "segundos_vendidos": {k: int(v) for k, v in seg.items()},
    "consumo_semanal_prom": {k: float(v) for k, v in (cons.sum() / (N / P)).items()},
    "mape": tabla_mape.round(2).to_dict(), "mae": tabla_mae.round(1).to_dict(), "resumen_modelos": resumen_modelos,
    "pedido": pedido, "simulacion": sim,
}
json.dump(out, open(f"{OUT}/resultados.json", "w"), ensure_ascii=False, indent=1, default=float)
pd.set_option("display.width", 220)
print(N, int(menus.sum()), round(menus.mean(), 1), menus.min(), menus.max())
print(tabla_mape.round(1)); print({m: round(v["MAPE_prom"], 2) for m, v in resumen_modelos.items()})
print({k: {kk: (round(vv, 2) if isinstance(vv, float) else vv) for kk, vv in v.items() if kk != "detalle"} for k, v in sim.items()})
print(pd.DataFrame(pedido).round(2).to_string())
print(seg)
