"""Datos del restaurante del caso (menú S/ 14 = entrada + segundo, lunes a sábado).

Módulo de solo datos, sin efectos secundarios: se puede importar sin correr simulaciones ni escribir
archivos. Lo usan datos/motor_restaurante.py (simulación y evaluación del motor) y
scripts/generar_seed_demo.py (SQL de la cuenta demo).

Parámetros informados por la propietaria: precios de compra, rotación de compras (R), vida útil de las
carnes (~2 días), 200 g de arroz por plato. Referenciales (supuestos del autor): gramos de proteína y
demás insumos por plato.
"""

PRECIO_SEGUNDO = 14  # el menú cuesta S/ 14: la entrada va incluida (precio 0 en la base)

# insumo: (unidad base, precio S/ por kg|L|unid, días entre compras R, vida útil en días operativos o None, presentación)
INSUMOS = {
    "Pollo":          ("g", 7.0, 2, 2, 250),
    "Carne de res":   ("g", 26.0, 2, 2, 250),
    "Carne molida":   ("g", 18.0, 2, 2, 250),
    "Mondongo":       ("g", 13.0, 2, 2, 250),
    "Arroz":          ("g", 3.85, 6, None, 1000),
    "Fideo":          ("g", 4.0, 6, None, 1000),
    "Papa":           ("g", 4.7, 6, None, 250),
    "Cebolla":        ("g", 5.0, 6, None, 250),
    "Tomate":         ("g", 6.0, 6, None, 250),
    "Ají":            ("g", 7.0, 6, None, 250),
    "Huevo":          ("g", 8.0, 6, None, 250),
    "Verdura china":  ("g", 8.0, 6, None, 250),
    "Ulluco":         ("g", 6.0, 6, None, 250),
    "Aceite":         ("ml", 6.0, 6, None, 1000),
    "Choclo":         ("unid", 3.0, 6, None, 1),
}
A = 200  # arroz por plato (dato de la propietaria)
SEGUNDOS = {  # nombre: (peso de popularidad, receta)
    "Pollo a la olla":        (3.0, {"Pollo": 250, "Papa": 180, "Cebolla": 30, "Huevo": 20, "Arroz": A}),
    "Pollada":                (3.0, {"Pollo": 300, "Papa": 200, "Ají": 15, "Aceite": 30, "Arroz": A}),
    "Arroz con pollo":        (3.0, {"Pollo": 250, "Cebolla": 30, "Ají": 15, "Aceite": 15, "Arroz": A}),
    "Lomo saltado":           (3.0, {"Carne de res": 180, "Cebolla": 80, "Tomate": 80, "Papa": 200, "Aceite": 30, "Arroz": A}),
    "Escabeche de pollo":     (1.5, {"Pollo": 250, "Cebolla": 120, "Ají": 15, "Aceite": 20, "Huevo": 30, "Arroz": A}),
    "Tallarín rojo":          (1.5, {"Fideo": 180, "Carne molida": 120, "Tomate": 150, "Cebolla": 50, "Aceite": 15}),
    "Tallarín verde con pollo": (1.5, {"Fideo": 180, "Pollo": 250, "Cebolla": 30, "Aceite": 15}),
    "Pollo salteado":         (1.5, {"Pollo": 200, "Cebolla": 80, "Tomate": 80, "Papa": 150, "Aceite": 20, "Arroz": A}),
    "Pollo oriental":         (1.5, {"Pollo": 200, "Verdura china": 80, "Cebolla": 50, "Aceite": 20, "Arroz": A}),
    "Pachamanca":             (1.5, {"Pollo": 150, "Carne de res": 100, "Papa": 200, "Choclo": 0.5, "Arroz": A}),
    "Estofado de pollo":      (1.5, {"Pollo": 250, "Papa": 150, "Tomate": 80, "Cebolla": 50, "Aceite": 15, "Arroz": A}),
    "Pollo al vino":          (1.5, {"Pollo": 250, "Papa": 100, "Cebolla": 60, "Aceite": 15, "Arroz": A}),
    "Mondonguito":            (1.2, {"Mondongo": 200, "Papa": 150, "Ají": 15, "Cebolla": 40, "Aceite": 15, "Arroz": A}),
    "Cau cau":                (1.2, {"Mondongo": 180, "Papa": 200, "Ají": 20, "Cebolla": 40, "Aceite": 15, "Arroz": A}),
    "Olluquito":              (0.7, {"Carne de res": 100, "Ulluco": 250, "Cebolla": 30, "Ají": 10, "Aceite": 10, "Arroz": A}),
}
ENTRADAS = {
    "Papa a la huancaína":    {"Papa": 200, "Ají": 20, "Huevo": 30},
    "Ocopa":                  {"Papa": 200, "Ají": 10, "Huevo": 30},
    "Huevo a la rusa":        {"Huevo": 60, "Papa": 100},
    "Ensalada rusa":          {"Papa": 120, "Huevo": 30},
    "Tequeños":               {"Aceite": 30},
    "Papa con crema de pimiento": {"Papa": 200, "Aceite": 10},
    "Salpicón de pollo":      {"Pollo": 100, "Papa": 80, "Tomate": 40, "Cebolla": 30},
    "Ensalada fresca":        {"Tomate": 80, "Cebolla": 40},
    "Ensalada cocida":        {"Papa": 100, "Choclo": 0.25},
    "Ensalada blanca":        {"Papa": 100, "Cebolla": 20},
}
