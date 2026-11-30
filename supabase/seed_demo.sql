-- =====================================================================
-- seed_demo.sql — datos para la cuenta DEMO con el restaurante REAL DEL CASO
--
-- ARCHIVO GENERADO: no editar a mano. Se regenera con
--     .venv/bin/python scripts/generar_seed_demo.py
-- a partir de datos/caso.py, datos/ventas_sinteticas.csv y datos/plan_menu.json.
-- Requiere la migración 0009 (categorías Entrada y Segundo, insumos.cada_dias y z, menu_planificado).
--
-- Restaurante: menú de S/ 14 = entrada + segundo, de lunes a sábado.
--   * 10 entradas (precio 0: van incluidas en el menú) y 15 segundos (precio S/ 14), con sus recetas.
--   * 15 insumos en unidad base (g, ml, unid) con su presentación de compra, vida útil, cada cuántos
--     días se compra (cada_dias = R) y z (0.5 en las carnes, que duran 2 días; 1.65 en el resto).
--   * 156 días operativos de ventas (26 semanas): UNA venta por día (cierre del día, 21:00 de Lima,
--     efectivo, mesa) con un renglón por plato. El trigger de venta_detalle descuenta el stock por receta.
--   * Menú planificado de esos días y de los próximos 14.
--   * Compras recientes (las carnes ayer o anteayer: quedan "por vencer"), mermas, gastos fijos y una nota.
--   * Stock final fijado con un movimiento 'ajuste' por insumo: 4 insumos bajo su punto de reorden.
--
-- NO crea usuarios ni borra la fila del restaurante ni sus perfiles (hay usuarios vinculados).
-- Se puede ejecutar cuantas veces se quiera: si "Restaurante Demo" existe, VACÍA solo sus datos y los
-- vuelve a cargar; si no existe, lo crea. Si hubiera más de uno con ese nombre, se detiene con un error.
-- No toca ningún otro restaurante: la cuenta real de la hermana queda aparte.
--
-- Fechas relativas a hoy (hora de Lima), calculadas AQUÍ y no al generar el archivo:
--   El CSV va del 2026-05-04 (lunes) al 2026-10-31 (sábado) = 182 días = 26 semanas exactas.
--   S = 7 × techo((hoy − 2026-10-31) / 7) días. Es múltiplo de 7, así que cada día conserva su día de la
--   semana. Cada fecha del CSV se mueve S días y, si queda después de hoy, se le restan 182 días: el
--   historial es circular y termina hoy (o el sábado anterior si hoy es domingo, que no se vende).
--   Como el CSV tiene semanas completas, el reciclado no deja huecos ni días repetidos.
--   Ejemplo (hoy = 2026-11-27): S = 28; el 2026-10-31 pasa al 2026-11-28 (futuro) y retrocede a 2026-05-30;
--   el último día con ventas queda en hoy.
--   El plan de los próximos 14 días copia el plan del día f − 182 (que existe gracias al ciclo).
--
-- Después de cargar, "supabase/refrescar_demo.sql" mueve las fechas hacia adelante cuando pasan los días.
-- =====================================================================

do $$
declare
  rest uuid;
  v_n int;                                                   -- cuántos "Restaurante Demo" hay
  p1 bigint; p2 bigint; p3 bigint;                           -- proveedores
  hoy date := (now() at time zone 'America/Lima')::date;
  s int;                                                     -- días que se mueven las fechas del CSV
  n_detalle int; n_esperado int; n_plan int; n_plan_futuro int;
  n_ventas int; n_movs int; n_compras int;
  v_resumen jsonb;

  -- Ventas del caso: fecha|tipo|plato|cantidad (una línea por plato y día).
  v_ventas constant text := $csv$2026-05-04|segundo|Pollada|14
2026-05-04|segundo|Pollo salteado|5
2026-05-04|segundo|Escabeche de pollo|11
2026-05-04|segundo|Lomo saltado|8
2026-05-04|segundo|Pollo al vino|8
2026-05-04|entrada|Papa con crema de pimiento|10
2026-05-04|entrada|Salpicón de pollo|11
2026-05-04|entrada|Ensalada fresca|8
2026-05-04|entrada|Ensalada cocida|10
2026-05-04|entrada|Ensalada blanca|7
2026-05-05|segundo|Escabeche de pollo|6
2026-05-05|segundo|Lomo saltado|11
2026-05-05|segundo|Arroz con pollo|10
2026-05-05|segundo|Tallarín rojo|8
2026-05-05|segundo|Pollo salteado|7
2026-05-05|entrada|Papa con crema de pimiento|8
2026-05-05|entrada|Salpicón de pollo|7
2026-05-05|entrada|Ensalada fresca|7
2026-05-05|entrada|Ensalada cocida|13
2026-05-05|entrada|Ensalada blanca|7
2026-05-06|segundo|Estofado de pollo|9
2026-05-06|segundo|Tallarín verde con pollo|6
2026-05-06|segundo|Lomo saltado|13
2026-05-06|segundo|Cau cau|8
2026-05-06|segundo|Arroz con pollo|15
2026-05-06|entrada|Papa con crema de pimiento|8
2026-05-06|entrada|Salpicón de pollo|11
2026-05-06|entrada|Ensalada fresca|11
2026-05-06|entrada|Ensalada cocida|8
2026-05-06|entrada|Ensalada blanca|13
2026-05-07|segundo|Pachamanca|7
2026-05-07|segundo|Tallarín rojo|6
2026-05-07|segundo|Pollo salteado|1
2026-05-07|segundo|Lomo saltado|15
2026-05-07|segundo|Escabeche de pollo|11
2026-05-07|entrada|Papa con crema de pimiento|8
2026-05-07|entrada|Salpicón de pollo|7
2026-05-07|entrada|Ensalada fresca|8
2026-05-07|entrada|Ensalada cocida|6
2026-05-07|entrada|Ensalada blanca|11
2026-05-08|segundo|Mondonguito|5
2026-05-08|segundo|Olluquito|4
2026-05-08|segundo|Pollo a la olla|18
2026-05-08|segundo|Lomo saltado|7
2026-05-08|segundo|Pachamanca|7
2026-05-08|entrada|Papa con crema de pimiento|9
2026-05-08|entrada|Salpicón de pollo|6
2026-05-08|entrada|Ensalada fresca|13
2026-05-08|entrada|Ensalada cocida|3
2026-05-08|entrada|Ensalada blanca|10
2026-05-09|segundo|Arroz con pollo|13
2026-05-09|segundo|Pollo oriental|6
2026-05-09|segundo|Escabeche de pollo|8
2026-05-09|segundo|Pollo a la olla|14
2026-05-09|segundo|Pollada|7
2026-05-09|entrada|Papa con crema de pimiento|7
2026-05-09|entrada|Salpicón de pollo|15
2026-05-09|entrada|Ensalada fresca|11
2026-05-09|entrada|Ensalada cocida|8
2026-05-09|entrada|Ensalada blanca|7
2026-05-11|segundo|Pollo salteado|8
2026-05-11|segundo|Tallarín rojo|7
2026-05-11|segundo|Mondonguito|7
2026-05-11|segundo|Arroz con pollo|17
2026-05-11|segundo|Tallarín verde con pollo|4
2026-05-11|entrada|Papa a la huancaína|9
2026-05-11|entrada|Ocopa|11
2026-05-11|entrada|Huevo a la rusa|8
2026-05-11|entrada|Ensalada rusa|7
2026-05-11|entrada|Tequeños|8
2026-05-12|segundo|Pollo salteado|4
2026-05-12|segundo|Lomo saltado|6
2026-05-12|segundo|Pollo oriental|4
2026-05-12|segundo|Pollada|9
2026-05-12|segundo|Arroz con pollo|7
2026-05-12|entrada|Papa a la huancaína|9
2026-05-12|entrada|Ocopa|4
2026-05-12|entrada|Huevo a la rusa|5
2026-05-12|entrada|Ensalada rusa|5
2026-05-12|entrada|Tequeños|7
2026-05-13|segundo|Pollada|13
2026-05-13|segundo|Pollo salteado|8
2026-05-13|segundo|Estofado de pollo|4
2026-05-13|segundo|Escabeche de pollo|6
2026-05-13|segundo|Tallarín verde con pollo|4
2026-05-13|entrada|Papa a la huancaína|8
2026-05-13|entrada|Ocopa|6
2026-05-13|entrada|Huevo a la rusa|4
2026-05-13|entrada|Ensalada rusa|8
2026-05-13|entrada|Tequeños|9
2026-05-14|segundo|Cau cau|6
2026-05-14|segundo|Pollada|11
2026-05-14|segundo|Lomo saltado|15
2026-05-14|segundo|Pollo a la olla|16
2026-05-14|segundo|Tallarín rojo|4
2026-05-14|entrada|Papa a la huancaína|13
2026-05-14|entrada|Ocopa|9
2026-05-14|entrada|Huevo a la rusa|8
2026-05-14|entrada|Ensalada rusa|13
2026-05-14|entrada|Tequeños|9
2026-05-15|segundo|Tallarín verde con pollo|4
2026-05-15|segundo|Lomo saltado|14
2026-05-15|segundo|Arroz con pollo|12
2026-05-15|segundo|Estofado de pollo|7
2026-05-15|segundo|Pollo a la olla|18
2026-05-15|entrada|Papa a la huancaína|11
2026-05-15|entrada|Ocopa|16
2026-05-15|entrada|Huevo a la rusa|13
2026-05-15|entrada|Ensalada rusa|5
2026-05-15|entrada|Tequeños|10
2026-05-16|segundo|Pollo al vino|4
2026-05-16|segundo|Pollada|16
2026-05-16|segundo|Estofado de pollo|6
2026-05-16|segundo|Arroz con pollo|18
2026-05-16|segundo|Pollo oriental|5
2026-05-16|entrada|Papa a la huancaína|10
2026-05-16|entrada|Ocopa|9
2026-05-16|entrada|Huevo a la rusa|10
2026-05-16|entrada|Ensalada rusa|11
2026-05-16|entrada|Tequeños|9
2026-05-18|segundo|Tallarín rojo|4
2026-05-18|segundo|Mondonguito|6
2026-05-18|segundo|Pollada|13
2026-05-18|segundo|Arroz con pollo|8
2026-05-18|segundo|Lomo saltado|11
2026-05-18|entrada|Papa con crema de pimiento|5
2026-05-18|entrada|Salpicón de pollo|7
2026-05-18|entrada|Ensalada fresca|13
2026-05-18|entrada|Ensalada cocida|11
2026-05-18|entrada|Ensalada blanca|6
2026-05-19|segundo|Pollada|11
2026-05-19|segundo|Tallarín rojo|4
2026-05-19|segundo|Arroz con pollo|5
2026-05-19|segundo|Lomo saltado|7
2026-05-19|segundo|Pollo a la olla|8
2026-05-19|entrada|Papa con crema de pimiento|7
2026-05-19|entrada|Salpicón de pollo|8
2026-05-19|entrada|Ensalada fresca|7
2026-05-19|entrada|Ensalada cocida|6
2026-05-19|entrada|Ensalada blanca|7
2026-05-20|segundo|Arroz con pollo|19
2026-05-20|segundo|Tallarín verde con pollo|9
2026-05-20|segundo|Olluquito|3
2026-05-20|segundo|Tallarín rojo|10
2026-05-20|segundo|Mondonguito|9
2026-05-20|entrada|Papa con crema de pimiento|9
2026-05-20|entrada|Salpicón de pollo|10
2026-05-20|entrada|Ensalada fresca|12
2026-05-20|entrada|Ensalada cocida|13
2026-05-20|entrada|Ensalada blanca|6
2026-05-21|segundo|Olluquito|6
2026-05-21|segundo|Escabeche de pollo|2
2026-05-21|segundo|Pollada|5
2026-05-21|segundo|Pollo a la olla|12
2026-05-21|segundo|Arroz con pollo|7
2026-05-21|entrada|Papa con crema de pimiento|7
2026-05-21|entrada|Salpicón de pollo|8
2026-05-21|entrada|Ensalada fresca|5
2026-05-21|entrada|Ensalada cocida|9
2026-05-21|entrada|Ensalada blanca|3
2026-05-22|segundo|Olluquito|4
2026-05-22|segundo|Tallarín verde con pollo|4
2026-05-22|segundo|Tallarín rojo|13
2026-05-22|segundo|Lomo saltado|18
2026-05-22|segundo|Estofado de pollo|9
2026-05-22|entrada|Papa con crema de pimiento|5
2026-05-22|entrada|Salpicón de pollo|15
2026-05-22|entrada|Ensalada fresca|18
2026-05-22|entrada|Ensalada cocida|6
2026-05-22|entrada|Ensalada blanca|4
2026-05-23|segundo|Lomo saltado|9
2026-05-23|segundo|Tallarín verde con pollo|8
2026-05-23|segundo|Pollo a la olla|18
2026-05-23|segundo|Arroz con pollo|9
2026-05-23|segundo|Pollo salteado|8
2026-05-23|entrada|Papa con crema de pimiento|12
2026-05-23|entrada|Salpicón de pollo|16
2026-05-23|entrada|Ensalada fresca|8
2026-05-23|entrada|Ensalada cocida|10
2026-05-23|entrada|Ensalada blanca|6
2026-05-25|segundo|Lomo saltado|10
2026-05-25|segundo|Mondonguito|4
2026-05-25|segundo|Pachamanca|3
2026-05-25|segundo|Tallarín rojo|1
2026-05-25|segundo|Pollo a la olla|12
2026-05-25|entrada|Papa a la huancaína|6
2026-05-25|entrada|Ocopa|4
2026-05-25|entrada|Huevo a la rusa|6
2026-05-25|entrada|Ensalada rusa|7
2026-05-25|entrada|Tequeños|7
2026-05-26|segundo|Lomo saltado|13
2026-05-26|segundo|Escabeche de pollo|3
2026-05-26|segundo|Pollo a la olla|9
2026-05-26|segundo|Pollada|10
2026-05-26|segundo|Pollo al vino|5
2026-05-26|entrada|Papa a la huancaína|5
2026-05-26|entrada|Ocopa|5
2026-05-26|entrada|Huevo a la rusa|13
2026-05-26|entrada|Ensalada rusa|10
2026-05-26|entrada|Tequeños|7
2026-05-27|segundo|Lomo saltado|14
2026-05-27|segundo|Pollo oriental|4
2026-05-27|segundo|Tallarín rojo|8
2026-05-27|segundo|Pachamanca|4
2026-05-27|segundo|Arroz con pollo|11
2026-05-27|entrada|Papa a la huancaína|9
2026-05-27|entrada|Ocopa|9
2026-05-27|entrada|Huevo a la rusa|7
2026-05-27|entrada|Ensalada rusa|10
2026-05-27|entrada|Tequeños|6
2026-05-28|segundo|Escabeche de pollo|8
2026-05-28|segundo|Cau cau|5
2026-05-28|segundo|Mondonguito|5
2026-05-28|segundo|Pollada|17
2026-05-28|segundo|Pollo salteado|11
2026-05-28|entrada|Papa a la huancaína|6
2026-05-28|entrada|Ocopa|12
2026-05-28|entrada|Huevo a la rusa|6
2026-05-28|entrada|Ensalada rusa|10
2026-05-28|entrada|Tequeños|12
2026-05-29|segundo|Pollo a la olla|16
2026-05-29|segundo|Pollo salteado|8
2026-05-29|segundo|Arroz con pollo|16
2026-05-29|segundo|Escabeche de pollo|4
2026-05-29|segundo|Pollo oriental|4
2026-05-29|entrada|Papa a la huancaína|13
2026-05-29|entrada|Ocopa|5
2026-05-29|entrada|Huevo a la rusa|17
2026-05-29|entrada|Ensalada rusa|5
2026-05-29|entrada|Tequeños|8
2026-05-30|segundo|Lomo saltado|14
2026-05-30|segundo|Pollo a la olla|8
2026-05-30|segundo|Pollo al vino|8
2026-05-30|segundo|Escabeche de pollo|8
2026-05-30|segundo|Cau cau|6
2026-05-30|entrada|Papa a la huancaína|5
2026-05-30|entrada|Ocopa|9
2026-05-30|entrada|Huevo a la rusa|9
2026-05-30|entrada|Ensalada rusa|9
2026-05-30|entrada|Tequeños|12
2026-06-01|segundo|Cau cau|5
2026-06-01|segundo|Tallarín verde con pollo|7
2026-06-01|segundo|Pollada|9
2026-06-01|segundo|Pachamanca|8
2026-06-01|segundo|Lomo saltado|10
2026-06-01|entrada|Papa con crema de pimiento|8
2026-06-01|entrada|Salpicón de pollo|8
2026-06-01|entrada|Ensalada fresca|6
2026-06-01|entrada|Ensalada cocida|7
2026-06-01|entrada|Ensalada blanca|10
2026-06-02|segundo|Lomo saltado|6
2026-06-02|segundo|Pollo a la olla|11
2026-06-02|segundo|Pollo salteado|5
2026-06-02|segundo|Arroz con pollo|5
2026-06-02|segundo|Estofado de pollo|3
2026-06-02|entrada|Papa con crema de pimiento|5
2026-06-02|entrada|Salpicón de pollo|2
2026-06-02|entrada|Ensalada fresca|9
2026-06-02|entrada|Ensalada cocida|7
2026-06-02|entrada|Ensalada blanca|7
2026-06-03|segundo|Pollo a la olla|11
2026-06-03|segundo|Tallarín verde con pollo|3
2026-06-03|segundo|Escabeche de pollo|11
2026-06-03|segundo|Pollo salteado|8
2026-06-03|segundo|Pollo al vino|4
2026-06-03|entrada|Papa con crema de pimiento|8
2026-06-03|entrada|Salpicón de pollo|4
2026-06-03|entrada|Ensalada fresca|5
2026-06-03|entrada|Ensalada cocida|13
2026-06-03|entrada|Ensalada blanca|7
2026-06-04|segundo|Pollada|14
2026-06-04|segundo|Estofado de pollo|5
2026-06-04|segundo|Arroz con pollo|9
2026-06-04|segundo|Lomo saltado|14
2026-06-04|segundo|Tallarín verde con pollo|4
2026-06-04|entrada|Papa con crema de pimiento|11
2026-06-04|entrada|Salpicón de pollo|7
2026-06-04|entrada|Ensalada fresca|10
2026-06-04|entrada|Ensalada cocida|10
2026-06-04|entrada|Ensalada blanca|8
2026-06-05|segundo|Cau cau|2
2026-06-05|segundo|Pollo a la olla|17
2026-06-05|segundo|Pollada|13
2026-06-05|segundo|Pollo salteado|9
2026-06-05|segundo|Arroz con pollo|9
2026-06-05|entrada|Papa con crema de pimiento|10
2026-06-05|entrada|Salpicón de pollo|8
2026-06-05|entrada|Ensalada fresca|8
2026-06-05|entrada|Ensalada cocida|11
2026-06-05|entrada|Ensalada blanca|13
2026-06-06|segundo|Pollo oriental|8
2026-06-06|segundo|Pollo a la olla|14
2026-06-06|segundo|Lomo saltado|7
2026-06-06|segundo|Arroz con pollo|8
2026-06-06|segundo|Mondonguito|6
2026-06-06|entrada|Papa con crema de pimiento|7
2026-06-06|entrada|Salpicón de pollo|8
2026-06-06|entrada|Ensalada fresca|7
2026-06-06|entrada|Ensalada cocida|10
2026-06-06|entrada|Ensalada blanca|11
2026-06-08|segundo|Pollo a la olla|13
2026-06-08|segundo|Cau cau|5
2026-06-08|segundo|Escabeche de pollo|7
2026-06-08|segundo|Pollo al vino|6
2026-06-08|segundo|Pollada|8
2026-06-08|entrada|Papa a la huancaína|8
2026-06-08|entrada|Ocopa|7
2026-06-08|entrada|Huevo a la rusa|5
2026-06-08|entrada|Ensalada rusa|7
2026-06-08|entrada|Tequeños|12
2026-06-09|segundo|Pollo al vino|4
2026-06-09|segundo|Arroz con pollo|12
2026-06-09|segundo|Mondonguito|3
2026-06-09|segundo|Pollo a la olla|9
2026-06-09|segundo|Lomo saltado|9
2026-06-09|entrada|Papa a la huancaína|15
2026-06-09|entrada|Ocopa|4
2026-06-09|entrada|Huevo a la rusa|6
2026-06-09|entrada|Ensalada rusa|10
2026-06-09|entrada|Tequeños|2
2026-06-10|segundo|Escabeche de pollo|9
2026-06-10|segundo|Tallarín verde con pollo|8
2026-06-10|segundo|Tallarín rojo|10
2026-06-10|segundo|Pollada|13
2026-06-10|segundo|Pollo oriental|12
2026-06-10|entrada|Papa a la huancaína|16
2026-06-10|entrada|Ocopa|7
2026-06-10|entrada|Huevo a la rusa|14
2026-06-10|entrada|Ensalada rusa|9
2026-06-10|entrada|Tequeños|6
2026-06-11|segundo|Pollo al vino|6
2026-06-11|segundo|Pollada|12
2026-06-11|segundo|Olluquito|4
2026-06-11|segundo|Pachamanca|4
2026-06-11|segundo|Tallarín rojo|6
2026-06-11|entrada|Papa a la huancaína|3
2026-06-11|entrada|Ocopa|9
2026-06-11|entrada|Huevo a la rusa|7
2026-06-11|entrada|Ensalada rusa|5
2026-06-11|entrada|Tequeños|8
2026-06-12|segundo|Lomo saltado|19
2026-06-12|segundo|Tallarín rojo|7
2026-06-12|segundo|Pollo al vino|5
2026-06-12|segundo|Pollo a la olla|15
2026-06-12|segundo|Tallarín verde con pollo|7
2026-06-12|entrada|Papa a la huancaína|11
2026-06-12|entrada|Ocopa|14
2026-06-12|entrada|Huevo a la rusa|8
2026-06-12|entrada|Ensalada rusa|8
2026-06-12|entrada|Tequeños|12
2026-06-13|segundo|Pachamanca|8
2026-06-13|segundo|Lomo saltado|16
2026-06-13|segundo|Escabeche de pollo|11
2026-06-13|segundo|Olluquito|2
2026-06-13|segundo|Pollo oriental|13
2026-06-13|entrada|Papa a la huancaína|7
2026-06-13|entrada|Ocopa|12
2026-06-13|entrada|Huevo a la rusa|12
2026-06-13|entrada|Ensalada rusa|5
2026-06-13|entrada|Tequeños|14
2026-06-15|segundo|Pollada|9
2026-06-15|segundo|Pollo salteado|5
2026-06-15|segundo|Lomo saltado|6
2026-06-15|segundo|Tallarín verde con pollo|9
2026-06-15|segundo|Mondonguito|4
2026-06-15|entrada|Papa con crema de pimiento|4
2026-06-15|entrada|Salpicón de pollo|5
2026-06-15|entrada|Ensalada fresca|10
2026-06-15|entrada|Ensalada cocida|6
2026-06-15|entrada|Ensalada blanca|8
2026-06-16|segundo|Mondonguito|8
2026-06-16|segundo|Pollo a la olla|11
2026-06-16|segundo|Tallarín rojo|7
2026-06-16|segundo|Pachamanca|7
2026-06-16|segundo|Lomo saltado|13
2026-06-16|entrada|Papa con crema de pimiento|13
2026-06-16|entrada|Salpicón de pollo|5
2026-06-16|entrada|Ensalada fresca|11
2026-06-16|entrada|Ensalada cocida|9
2026-06-16|entrada|Ensalada blanca|8
2026-06-17|segundo|Pollo al vino|8
2026-06-17|segundo|Pollo salteado|5
2026-06-17|segundo|Escabeche de pollo|9
2026-06-17|segundo|Estofado de pollo|10
2026-06-17|segundo|Arroz con pollo|9
2026-06-17|entrada|Papa con crema de pimiento|7
2026-06-17|entrada|Salpicón de pollo|7
2026-06-17|entrada|Ensalada fresca|9
2026-06-17|entrada|Ensalada cocida|11
2026-06-17|entrada|Ensalada blanca|7
2026-06-18|segundo|Tallarín verde con pollo|6
2026-06-18|segundo|Cau cau|4
2026-06-18|segundo|Mondonguito|3
2026-06-18|segundo|Pollo oriental|7
2026-06-18|segundo|Pollada|19
2026-06-18|entrada|Papa con crema de pimiento|8
2026-06-18|entrada|Salpicón de pollo|11
2026-06-18|entrada|Ensalada fresca|6
2026-06-18|entrada|Ensalada cocida|9
2026-06-18|entrada|Ensalada blanca|5
2026-06-19|segundo|Pollada|24
2026-06-19|segundo|Estofado de pollo|12
2026-06-19|segundo|Mondonguito|9
2026-06-19|segundo|Tallarín rojo|3
2026-06-19|segundo|Escabeche de pollo|7
2026-06-19|entrada|Papa con crema de pimiento|11
2026-06-19|entrada|Salpicón de pollo|12
2026-06-19|entrada|Ensalada fresca|11
2026-06-19|entrada|Ensalada cocida|9
2026-06-19|entrada|Ensalada blanca|12
2026-06-20|segundo|Olluquito|4
2026-06-20|segundo|Pollo a la olla|17
2026-06-20|segundo|Arroz con pollo|25
2026-06-20|segundo|Mondonguito|4
2026-06-20|segundo|Cau cau|4
2026-06-20|entrada|Papa con crema de pimiento|10
2026-06-20|entrada|Salpicón de pollo|7
2026-06-20|entrada|Ensalada fresca|8
2026-06-20|entrada|Ensalada cocida|13
2026-06-20|entrada|Ensalada blanca|16
2026-06-22|segundo|Escabeche de pollo|10
2026-06-22|segundo|Pachamanca|12
2026-06-22|segundo|Tallarín verde con pollo|5
2026-06-22|segundo|Tallarín rojo|10
2026-06-22|segundo|Estofado de pollo|8
2026-06-22|entrada|Papa a la huancaína|11
2026-06-22|entrada|Ocopa|8
2026-06-22|entrada|Huevo a la rusa|10
2026-06-22|entrada|Ensalada rusa|10
2026-06-22|entrada|Tequeños|6
2026-06-23|segundo|Pachamanca|6
2026-06-23|segundo|Tallarín rojo|6
2026-06-23|segundo|Pollo oriental|8
2026-06-23|segundo|Lomo saltado|18
2026-06-23|segundo|Pollo a la olla|16
2026-06-23|entrada|Papa a la huancaína|11
2026-06-23|entrada|Ocopa|10
2026-06-23|entrada|Huevo a la rusa|7
2026-06-23|entrada|Ensalada rusa|18
2026-06-23|entrada|Tequeños|8
2026-06-24|segundo|Pollo a la olla|19
2026-06-24|segundo|Mondonguito|6
2026-06-24|segundo|Tallarín rojo|10
2026-06-24|segundo|Estofado de pollo|1
2026-06-24|segundo|Pollo salteado|10
2026-06-24|entrada|Papa a la huancaína|11
2026-06-24|entrada|Ocopa|11
2026-06-24|entrada|Huevo a la rusa|12
2026-06-24|entrada|Ensalada rusa|7
2026-06-24|entrada|Tequeños|5
2026-06-25|segundo|Pollo salteado|10
2026-06-25|segundo|Tallarín rojo|3
2026-06-25|segundo|Pollo a la olla|10
2026-06-25|segundo|Pollada|7
2026-06-25|segundo|Lomo saltado|8
2026-06-25|entrada|Papa a la huancaína|9
2026-06-25|entrada|Ocopa|4
2026-06-25|entrada|Huevo a la rusa|9
2026-06-25|entrada|Ensalada rusa|8
2026-06-25|entrada|Tequeños|8
2026-06-26|segundo|Estofado de pollo|5
2026-06-26|segundo|Pollada|9
2026-06-26|segundo|Tallarín rojo|5
2026-06-26|segundo|Pollo al vino|11
2026-06-26|segundo|Pollo oriental|8
2026-06-26|entrada|Papa a la huancaína|10
2026-06-26|entrada|Ocopa|10
2026-06-26|entrada|Huevo a la rusa|7
2026-06-26|entrada|Ensalada rusa|8
2026-06-26|entrada|Tequeños|3
2026-06-27|segundo|Mondonguito|8
2026-06-27|segundo|Tallarín rojo|14
2026-06-27|segundo|Pollo salteado|10
2026-06-27|segundo|Cau cau|7
2026-06-27|segundo|Pollada|16
2026-06-27|entrada|Papa a la huancaína|11
2026-06-27|entrada|Ocopa|9
2026-06-27|entrada|Huevo a la rusa|12
2026-06-27|entrada|Ensalada rusa|13
2026-06-27|entrada|Tequeños|10
2026-06-29|segundo|Tallarín verde con pollo|8
2026-06-29|segundo|Pachamanca|12
2026-06-29|segundo|Cau cau|9
2026-06-29|segundo|Pollo salteado|12
2026-06-29|segundo|Pollo oriental|4
2026-06-29|entrada|Papa con crema de pimiento|4
2026-06-29|entrada|Salpicón de pollo|10
2026-06-29|entrada|Ensalada fresca|6
2026-06-29|entrada|Ensalada cocida|12
2026-06-29|entrada|Ensalada blanca|13
2026-06-30|segundo|Escabeche de pollo|6
2026-06-30|segundo|Pollada|17
2026-06-30|segundo|Olluquito|4
2026-06-30|segundo|Pachamanca|8
2026-06-30|segundo|Lomo saltado|11
2026-06-30|entrada|Papa con crema de pimiento|8
2026-06-30|entrada|Salpicón de pollo|7
2026-06-30|entrada|Ensalada fresca|10
2026-06-30|entrada|Ensalada cocida|12
2026-06-30|entrada|Ensalada blanca|9
2026-07-01|segundo|Pollo al vino|5
2026-07-01|segundo|Mondonguito|8
2026-07-01|segundo|Olluquito|5
2026-07-01|segundo|Arroz con pollo|16
2026-07-01|segundo|Cau cau|4
2026-07-01|entrada|Papa con crema de pimiento|12
2026-07-01|entrada|Salpicón de pollo|5
2026-07-01|entrada|Ensalada fresca|8
2026-07-01|entrada|Ensalada cocida|5
2026-07-01|entrada|Ensalada blanca|8
2026-07-02|segundo|Pachamanca|12
2026-07-02|segundo|Pollo a la olla|13
2026-07-02|segundo|Tallarín verde con pollo|6
2026-07-02|segundo|Lomo saltado|15
2026-07-02|segundo|Pollo salteado|5
2026-07-02|entrada|Papa con crema de pimiento|6
2026-07-02|entrada|Salpicón de pollo|7
2026-07-02|entrada|Ensalada fresca|16
2026-07-02|entrada|Ensalada cocida|5
2026-07-02|entrada|Ensalada blanca|17
2026-07-03|segundo|Pollo salteado|9
2026-07-03|segundo|Tallarín verde con pollo|2
2026-07-03|segundo|Escabeche de pollo|7
2026-07-03|segundo|Pollo a la olla|18
2026-07-03|segundo|Arroz con pollo|9
2026-07-03|entrada|Papa con crema de pimiento|8
2026-07-03|entrada|Salpicón de pollo|8
2026-07-03|entrada|Ensalada fresca|9
2026-07-03|entrada|Ensalada cocida|10
2026-07-03|entrada|Ensalada blanca|10
2026-07-04|segundo|Pollo al vino|8
2026-07-04|segundo|Pachamanca|4
2026-07-04|segundo|Lomo saltado|15
2026-07-04|segundo|Pollo salteado|4
2026-07-04|segundo|Tallarín verde con pollo|7
2026-07-04|entrada|Papa con crema de pimiento|4
2026-07-04|entrada|Salpicón de pollo|9
2026-07-04|entrada|Ensalada fresca|10
2026-07-04|entrada|Ensalada cocida|8
2026-07-04|entrada|Ensalada blanca|7
2026-07-06|segundo|Tallarín verde con pollo|6
2026-07-06|segundo|Pollo a la olla|13
2026-07-06|segundo|Tallarín rojo|6
2026-07-06|segundo|Estofado de pollo|3
2026-07-06|segundo|Arroz con pollo|9
2026-07-06|entrada|Papa a la huancaína|6
2026-07-06|entrada|Ocopa|7
2026-07-06|entrada|Huevo a la rusa|7
2026-07-06|entrada|Ensalada rusa|10
2026-07-06|entrada|Tequeños|7
2026-07-07|segundo|Tallarín rojo|14
2026-07-07|segundo|Escabeche de pollo|7
2026-07-07|segundo|Tallarín verde con pollo|7
2026-07-07|segundo|Lomo saltado|10
2026-07-07|segundo|Pollo al vino|7
2026-07-07|entrada|Papa a la huancaína|10
2026-07-07|entrada|Ocopa|13
2026-07-07|entrada|Huevo a la rusa|7
2026-07-07|entrada|Ensalada rusa|7
2026-07-07|entrada|Tequeños|8
2026-07-08|segundo|Pollo a la olla|13
2026-07-08|segundo|Cau cau|4
2026-07-08|segundo|Mondonguito|4
2026-07-08|segundo|Lomo saltado|12
2026-07-08|segundo|Olluquito|1
2026-07-08|entrada|Papa a la huancaína|4
2026-07-08|entrada|Ocopa|10
2026-07-08|entrada|Huevo a la rusa|7
2026-07-08|entrada|Ensalada rusa|8
2026-07-08|entrada|Tequeños|5
2026-07-09|segundo|Lomo saltado|11
2026-07-09|segundo|Escabeche de pollo|5
2026-07-09|segundo|Mondonguito|3
2026-07-09|segundo|Tallarín verde con pollo|5
2026-07-09|segundo|Pachamanca|7
2026-07-09|entrada|Papa a la huancaína|5
2026-07-09|entrada|Ocopa|10
2026-07-09|entrada|Huevo a la rusa|4
2026-07-09|entrada|Ensalada rusa|7
2026-07-09|entrada|Tequeños|5
2026-07-10|segundo|Escabeche de pollo|4
2026-07-10|segundo|Pachamanca|7
2026-07-10|segundo|Lomo saltado|22
2026-07-10|segundo|Pollo salteado|11
2026-07-10|segundo|Cau cau|6
2026-07-10|entrada|Papa a la huancaína|15
2026-07-10|entrada|Ocopa|7
2026-07-10|entrada|Huevo a la rusa|9
2026-07-10|entrada|Ensalada rusa|7
2026-07-10|entrada|Tequeños|12
2026-07-11|segundo|Arroz con pollo|11
2026-07-11|segundo|Tallarín rojo|9
2026-07-11|segundo|Lomo saltado|14
2026-07-11|segundo|Pollo a la olla|18
2026-07-11|segundo|Pachamanca|3
2026-07-11|entrada|Papa a la huancaína|6
2026-07-11|entrada|Ocopa|19
2026-07-11|entrada|Huevo a la rusa|11
2026-07-11|entrada|Ensalada rusa|10
2026-07-11|entrada|Tequeños|9
2026-07-13|segundo|Pollada|12
2026-07-13|segundo|Mondonguito|4
2026-07-13|segundo|Lomo saltado|17
2026-07-13|segundo|Arroz con pollo|9
2026-07-13|segundo|Estofado de pollo|3
2026-07-13|entrada|Papa con crema de pimiento|8
2026-07-13|entrada|Salpicón de pollo|10
2026-07-13|entrada|Ensalada fresca|12
2026-07-13|entrada|Ensalada cocida|8
2026-07-13|entrada|Ensalada blanca|7
2026-07-14|segundo|Tallarín verde con pollo|7
2026-07-14|segundo|Pollada|21
2026-07-14|segundo|Arroz con pollo|12
2026-07-14|segundo|Estofado de pollo|7
2026-07-14|segundo|Cau cau|7
2026-07-14|entrada|Papa con crema de pimiento|8
2026-07-14|entrada|Salpicón de pollo|12
2026-07-14|entrada|Ensalada fresca|14
2026-07-14|entrada|Ensalada cocida|8
2026-07-14|entrada|Ensalada blanca|12
2026-07-15|segundo|Arroz con pollo|10
2026-07-15|segundo|Escabeche de pollo|11
2026-07-15|segundo|Estofado de pollo|4
2026-07-15|segundo|Pollo a la olla|11
2026-07-15|segundo|Pollo oriental|8
2026-07-15|entrada|Papa con crema de pimiento|3
2026-07-15|entrada|Salpicón de pollo|12
2026-07-15|entrada|Ensalada fresca|8
2026-07-15|entrada|Ensalada cocida|10
2026-07-15|entrada|Ensalada blanca|11
2026-07-16|segundo|Pollo al vino|4
2026-07-16|segundo|Lomo saltado|13
2026-07-16|segundo|Tallarín rojo|4
2026-07-16|segundo|Pollo salteado|5
2026-07-16|segundo|Pollo a la olla|15
2026-07-16|entrada|Papa con crema de pimiento|9
2026-07-16|entrada|Salpicón de pollo|4
2026-07-16|entrada|Ensalada fresca|15
2026-07-16|entrada|Ensalada cocida|7
2026-07-16|entrada|Ensalada blanca|6
2026-07-17|segundo|Arroz con pollo|12
2026-07-17|segundo|Tallarín verde con pollo|9
2026-07-17|segundo|Pollo a la olla|14
2026-07-17|segundo|Pollo oriental|12
2026-07-17|segundo|Pollo al vino|6
2026-07-17|entrada|Papa con crema de pimiento|11
2026-07-17|entrada|Salpicón de pollo|11
2026-07-17|entrada|Ensalada fresca|12
2026-07-17|entrada|Ensalada cocida|12
2026-07-17|entrada|Ensalada blanca|7
2026-07-18|segundo|Escabeche de pollo|7
2026-07-18|segundo|Tallarín verde con pollo|5
2026-07-18|segundo|Pollo a la olla|13
2026-07-18|segundo|Mondonguito|7
2026-07-18|segundo|Pollada|13
2026-07-18|entrada|Papa con crema de pimiento|10
2026-07-18|entrada|Salpicón de pollo|6
2026-07-18|entrada|Ensalada fresca|9
2026-07-18|entrada|Ensalada cocida|12
2026-07-18|entrada|Ensalada blanca|8
2026-07-20|segundo|Pollo al vino|1
2026-07-20|segundo|Pollo oriental|7
2026-07-20|segundo|Estofado de pollo|3
2026-07-20|segundo|Arroz con pollo|11
2026-07-20|segundo|Pollo a la olla|8
2026-07-20|entrada|Papa a la huancaína|5
2026-07-20|entrada|Ocopa|4
2026-07-20|entrada|Huevo a la rusa|6
2026-07-20|entrada|Ensalada rusa|3
2026-07-20|entrada|Tequeños|12
2026-07-21|segundo|Pollada|7
2026-07-21|segundo|Olluquito|1
2026-07-21|segundo|Lomo saltado|7
2026-07-21|segundo|Tallarín rojo|6
2026-07-21|segundo|Pollo a la olla|9
2026-07-21|entrada|Papa a la huancaína|10
2026-07-21|entrada|Ocopa|4
2026-07-21|entrada|Huevo a la rusa|5
2026-07-21|entrada|Ensalada rusa|5
2026-07-21|entrada|Tequeños|6
2026-07-22|segundo|Pollada|8
2026-07-22|segundo|Arroz con pollo|13
2026-07-22|segundo|Estofado de pollo|6
2026-07-22|segundo|Pollo a la olla|9
2026-07-22|segundo|Lomo saltado|7
2026-07-22|entrada|Papa a la huancaína|8
2026-07-22|entrada|Ocopa|6
2026-07-22|entrada|Huevo a la rusa|10
2026-07-22|entrada|Ensalada rusa|8
2026-07-22|entrada|Tequeños|11
2026-07-23|segundo|Pollo al vino|6
2026-07-23|segundo|Escabeche de pollo|7
2026-07-23|segundo|Pollo oriental|6
2026-07-23|segundo|Pachamanca|2
2026-07-23|segundo|Arroz con pollo|14
2026-07-23|entrada|Papa a la huancaína|10
2026-07-23|entrada|Ocopa|4
2026-07-23|entrada|Huevo a la rusa|5
2026-07-23|entrada|Ensalada rusa|5
2026-07-23|entrada|Tequeños|11
2026-07-24|segundo|Escabeche de pollo|16
2026-07-24|segundo|Mondonguito|3
2026-07-24|segundo|Pollo salteado|11
2026-07-24|segundo|Pollo al vino|8
2026-07-24|segundo|Cau cau|9
2026-07-24|entrada|Papa a la huancaína|10
2026-07-24|entrada|Ocopa|8
2026-07-24|entrada|Huevo a la rusa|8
2026-07-24|entrada|Ensalada rusa|13
2026-07-24|entrada|Tequeños|8
2026-07-25|segundo|Pollo al vino|9
2026-07-25|segundo|Pollada|14
2026-07-25|segundo|Pachamanca|9
2026-07-25|segundo|Pollo oriental|8
2026-07-25|segundo|Escabeche de pollo|6
2026-07-25|entrada|Papa a la huancaína|15
2026-07-25|entrada|Ocopa|9
2026-07-25|entrada|Huevo a la rusa|4
2026-07-25|entrada|Ensalada rusa|7
2026-07-25|entrada|Tequeños|11
2026-07-27|segundo|Tallarín verde con pollo|2
2026-07-27|segundo|Pollo a la olla|12
2026-07-27|segundo|Escabeche de pollo|2
2026-07-27|segundo|Arroz con pollo|10
2026-07-27|segundo|Pollada|4
2026-07-27|entrada|Papa con crema de pimiento|3
2026-07-27|entrada|Salpicón de pollo|7
2026-07-27|entrada|Ensalada fresca|7
2026-07-27|entrada|Ensalada cocida|7
2026-07-27|entrada|Ensalada blanca|6
2026-07-28|segundo|Pollo al vino|5
2026-07-28|segundo|Lomo saltado|9
2026-07-28|segundo|Pollo oriental|8
2026-07-28|segundo|Pollada|13
2026-07-28|segundo|Estofado de pollo|6
2026-07-28|entrada|Papa con crema de pimiento|8
2026-07-28|entrada|Salpicón de pollo|9
2026-07-28|entrada|Ensalada fresca|7
2026-07-28|entrada|Ensalada cocida|13
2026-07-28|entrada|Ensalada blanca|4
2026-07-29|segundo|Pachamanca|6
2026-07-29|segundo|Pollo salteado|4
2026-07-29|segundo|Pollada|8
2026-07-29|segundo|Lomo saltado|12
2026-07-29|segundo|Estofado de pollo|2
2026-07-29|entrada|Papa con crema de pimiento|3
2026-07-29|entrada|Salpicón de pollo|7
2026-07-29|entrada|Ensalada fresca|7
2026-07-29|entrada|Ensalada cocida|11
2026-07-29|entrada|Ensalada blanca|4
2026-07-30|segundo|Pollo oriental|3
2026-07-30|segundo|Arroz con pollo|5
2026-07-30|segundo|Pollo a la olla|8
2026-07-30|segundo|Pachamanca|7
2026-07-30|segundo|Lomo saltado|8
2026-07-30|entrada|Papa con crema de pimiento|5
2026-07-30|entrada|Salpicón de pollo|5
2026-07-30|entrada|Ensalada fresca|9
2026-07-30|entrada|Ensalada cocida|7
2026-07-30|entrada|Ensalada blanca|5
2026-07-31|segundo|Arroz con pollo|16
2026-07-31|segundo|Tallarín rojo|11
2026-07-31|segundo|Tallarín verde con pollo|4
2026-07-31|segundo|Pachamanca|9
2026-07-31|segundo|Pollada|12
2026-07-31|entrada|Papa con crema de pimiento|10
2026-07-31|entrada|Salpicón de pollo|8
2026-07-31|entrada|Ensalada fresca|11
2026-07-31|entrada|Ensalada cocida|9
2026-07-31|entrada|Ensalada blanca|14
2026-08-01|segundo|Escabeche de pollo|14
2026-08-01|segundo|Tallarín verde con pollo|9
2026-08-01|segundo|Pachamanca|6
2026-08-01|segundo|Estofado de pollo|11
2026-08-01|segundo|Mondonguito|8
2026-08-01|entrada|Papa con crema de pimiento|11
2026-08-01|entrada|Salpicón de pollo|10
2026-08-01|entrada|Ensalada fresca|7
2026-08-01|entrada|Ensalada cocida|12
2026-08-01|entrada|Ensalada blanca|8
2026-08-03|segundo|Pollo salteado|10
2026-08-03|segundo|Pollada|11
2026-08-03|segundo|Estofado de pollo|3
2026-08-03|segundo|Tallarín rojo|5
2026-08-03|segundo|Lomo saltado|10
2026-08-03|entrada|Papa a la huancaína|5
2026-08-03|entrada|Ocopa|7
2026-08-03|entrada|Huevo a la rusa|11
2026-08-03|entrada|Ensalada rusa|8
2026-08-03|entrada|Tequeños|8
2026-08-04|segundo|Estofado de pollo|6
2026-08-04|segundo|Arroz con pollo|7
2026-08-04|segundo|Pollo salteado|4
2026-08-04|segundo|Pollo a la olla|7
2026-08-04|segundo|Pollada|15
2026-08-04|entrada|Papa a la huancaína|9
2026-08-04|entrada|Ocopa|11
2026-08-04|entrada|Huevo a la rusa|7
2026-08-04|entrada|Ensalada rusa|7
2026-08-04|entrada|Tequeños|5
2026-08-05|segundo|Lomo saltado|12
2026-08-05|segundo|Estofado de pollo|6
2026-08-05|segundo|Escabeche de pollo|7
2026-08-05|segundo|Pollo oriental|6
2026-08-05|segundo|Arroz con pollo|16
2026-08-05|entrada|Papa a la huancaína|10
2026-08-05|entrada|Ocopa|10
2026-08-05|entrada|Huevo a la rusa|7
2026-08-05|entrada|Ensalada rusa|12
2026-08-05|entrada|Tequeños|8
2026-08-06|segundo|Pollo salteado|13
2026-08-06|segundo|Cau cau|5
2026-08-06|segundo|Pollo al vino|10
2026-08-06|segundo|Mondonguito|10
2026-08-06|segundo|Estofado de pollo|2
2026-08-06|entrada|Papa a la huancaína|9
2026-08-06|entrada|Ocopa|6
2026-08-06|entrada|Huevo a la rusa|9
2026-08-06|entrada|Ensalada rusa|10
2026-08-06|entrada|Tequeños|6
2026-08-07|segundo|Pollada|18
2026-08-07|segundo|Pollo al vino|11
2026-08-07|segundo|Pollo oriental|7
2026-08-07|segundo|Mondonguito|3
2026-08-07|segundo|Lomo saltado|16
2026-08-07|entrada|Papa a la huancaína|16
2026-08-07|entrada|Ocopa|10
2026-08-07|entrada|Huevo a la rusa|8
2026-08-07|entrada|Ensalada rusa|14
2026-08-07|entrada|Tequeños|7
2026-08-08|segundo|Estofado de pollo|3
2026-08-08|segundo|Cau cau|6
2026-08-08|segundo|Pollo salteado|8
2026-08-08|segundo|Pollada|24
2026-08-08|segundo|Tallarín verde con pollo|7
2026-08-08|entrada|Papa a la huancaína|9
2026-08-08|entrada|Ocopa|9
2026-08-08|entrada|Huevo a la rusa|11
2026-08-08|entrada|Ensalada rusa|10
2026-08-08|entrada|Tequeños|9
2026-08-10|segundo|Escabeche de pollo|6
2026-08-10|segundo|Pollada|7
2026-08-10|segundo|Arroz con pollo|7
2026-08-10|segundo|Lomo saltado|7
2026-08-10|segundo|Tallarín verde con pollo|6
2026-08-10|entrada|Papa con crema de pimiento|8
2026-08-10|entrada|Salpicón de pollo|7
2026-08-10|entrada|Ensalada fresca|6
2026-08-10|entrada|Ensalada cocida|3
2026-08-10|entrada|Ensalada blanca|9
2026-08-11|segundo|Pollo al vino|9
2026-08-11|segundo|Pollo salteado|7
2026-08-11|segundo|Cau cau|8
2026-08-11|segundo|Pollada|14
2026-08-11|segundo|Estofado de pollo|8
2026-08-11|entrada|Papa con crema de pimiento|11
2026-08-11|entrada|Salpicón de pollo|7
2026-08-11|entrada|Ensalada fresca|5
2026-08-11|entrada|Ensalada cocida|11
2026-08-11|entrada|Ensalada blanca|12
2026-08-12|segundo|Pollo oriental|9
2026-08-12|segundo|Mondonguito|5
2026-08-12|segundo|Arroz con pollo|9
2026-08-12|segundo|Escabeche de pollo|8
2026-08-12|segundo|Pollo al vino|7
2026-08-12|entrada|Papa con crema de pimiento|4
2026-08-12|entrada|Salpicón de pollo|7
2026-08-12|entrada|Ensalada fresca|12
2026-08-12|entrada|Ensalada cocida|9
2026-08-12|entrada|Ensalada blanca|6
2026-08-13|segundo|Pollada|16
2026-08-13|segundo|Pollo oriental|4
2026-08-13|segundo|Tallarín verde con pollo|8
2026-08-13|segundo|Estofado de pollo|9
2026-08-13|segundo|Pollo al vino|11
2026-08-13|entrada|Papa con crema de pimiento|9
2026-08-13|entrada|Salpicón de pollo|8
2026-08-13|entrada|Ensalada fresca|8
2026-08-13|entrada|Ensalada cocida|14
2026-08-13|entrada|Ensalada blanca|9
2026-08-14|segundo|Pollo a la olla|11
2026-08-14|segundo|Escabeche de pollo|9
2026-08-14|segundo|Pollo salteado|10
2026-08-14|segundo|Pollada|14
2026-08-14|segundo|Tallarín rojo|11
2026-08-14|entrada|Papa con crema de pimiento|11
2026-08-14|entrada|Salpicón de pollo|16
2026-08-14|entrada|Ensalada fresca|10
2026-08-14|entrada|Ensalada cocida|13
2026-08-14|entrada|Ensalada blanca|5
2026-08-15|segundo|Pollo al vino|5
2026-08-15|segundo|Mondonguito|2
2026-08-15|segundo|Pollo a la olla|11
2026-08-15|segundo|Pollo salteado|4
2026-08-15|segundo|Pollada|15
2026-08-15|entrada|Papa con crema de pimiento|3
2026-08-15|entrada|Salpicón de pollo|5
2026-08-15|entrada|Ensalada fresca|6
2026-08-15|entrada|Ensalada cocida|15
2026-08-15|entrada|Ensalada blanca|8
2026-08-17|segundo|Pollo salteado|8
2026-08-17|segundo|Olluquito|3
2026-08-17|segundo|Tallarín verde con pollo|6
2026-08-17|segundo|Cau cau|13
2026-08-17|segundo|Tallarín rojo|8
2026-08-17|entrada|Papa a la huancaína|7
2026-08-17|entrada|Ocopa|10
2026-08-17|entrada|Huevo a la rusa|7
2026-08-17|entrada|Ensalada rusa|4
2026-08-17|entrada|Tequeños|10
2026-08-18|segundo|Tallarín verde con pollo|2
2026-08-18|segundo|Pollo a la olla|14
2026-08-18|segundo|Pachamanca|3
2026-08-18|segundo|Lomo saltado|8
2026-08-18|segundo|Estofado de pollo|4
2026-08-18|entrada|Papa a la huancaína|5
2026-08-18|entrada|Ocopa|5
2026-08-18|entrada|Huevo a la rusa|5
2026-08-18|entrada|Ensalada rusa|8
2026-08-18|entrada|Tequeños|8
2026-08-19|segundo|Escabeche de pollo|4
2026-08-19|segundo|Cau cau|2
2026-08-19|segundo|Estofado de pollo|10
2026-08-19|segundo|Pollo a la olla|11
2026-08-19|segundo|Lomo saltado|11
2026-08-19|entrada|Papa a la huancaína|7
2026-08-19|entrada|Ocopa|10
2026-08-19|entrada|Huevo a la rusa|7
2026-08-19|entrada|Ensalada rusa|9
2026-08-19|entrada|Tequeños|5
2026-08-20|segundo|Estofado de pollo|8
2026-08-20|segundo|Pollo a la olla|14
2026-08-20|segundo|Escabeche de pollo|9
2026-08-20|segundo|Lomo saltado|11
2026-08-20|segundo|Tallarín rojo|8
2026-08-20|entrada|Papa a la huancaína|6
2026-08-20|entrada|Ocopa|13
2026-08-20|entrada|Huevo a la rusa|8
2026-08-20|entrada|Ensalada rusa|12
2026-08-20|entrada|Tequeños|11
2026-08-21|segundo|Pollo a la olla|11
2026-08-21|segundo|Cau cau|2
2026-08-21|segundo|Pollo al vino|6
2026-08-21|segundo|Escabeche de pollo|4
2026-08-21|segundo|Arroz con pollo|18
2026-08-21|entrada|Papa a la huancaína|4
2026-08-21|entrada|Ocopa|12
2026-08-21|entrada|Huevo a la rusa|9
2026-08-21|entrada|Ensalada rusa|9
2026-08-21|entrada|Tequeños|7
2026-08-22|segundo|Pollo oriental|6
2026-08-22|segundo|Arroz con pollo|17
2026-08-22|segundo|Pollo al vino|7
2026-08-22|segundo|Mondonguito|5
2026-08-22|segundo|Lomo saltado|20
2026-08-22|entrada|Papa a la huancaína|11
2026-08-22|entrada|Ocopa|12
2026-08-22|entrada|Huevo a la rusa|6
2026-08-22|entrada|Ensalada rusa|12
2026-08-22|entrada|Tequeños|14
2026-08-24|segundo|Lomo saltado|12
2026-08-24|segundo|Arroz con pollo|13
2026-08-24|segundo|Pollo oriental|7
2026-08-24|segundo|Tallarín verde con pollo|8
2026-08-24|segundo|Pollo al vino|10
2026-08-24|entrada|Papa con crema de pimiento|11
2026-08-24|entrada|Salpicón de pollo|9
2026-08-24|entrada|Ensalada fresca|6
2026-08-24|entrada|Ensalada cocida|10
2026-08-24|entrada|Ensalada blanca|14
2026-08-25|segundo|Arroz con pollo|5
2026-08-25|segundo|Pachamanca|5
2026-08-25|segundo|Pollada|7
2026-08-25|segundo|Pollo a la olla|11
2026-08-25|segundo|Pollo salteado|2
2026-08-25|entrada|Papa con crema de pimiento|7
2026-08-25|entrada|Salpicón de pollo|1
2026-08-25|entrada|Ensalada fresca|9
2026-08-25|entrada|Ensalada cocida|9
2026-08-25|entrada|Ensalada blanca|4
2026-08-26|segundo|Pollada|12
2026-08-26|segundo|Escabeche de pollo|6
2026-08-26|segundo|Pollo oriental|8
2026-08-26|segundo|Arroz con pollo|6
2026-08-26|segundo|Tallarín verde con pollo|7
2026-08-26|entrada|Papa con crema de pimiento|5
2026-08-26|entrada|Salpicón de pollo|9
2026-08-26|entrada|Ensalada fresca|7
2026-08-26|entrada|Ensalada cocida|8
2026-08-26|entrada|Ensalada blanca|10
2026-08-27|segundo|Estofado de pollo|10
2026-08-27|segundo|Tallarín rojo|5
2026-08-27|segundo|Escabeche de pollo|8
2026-08-27|segundo|Pollada|20
2026-08-27|segundo|Pachamanca|9
2026-08-27|entrada|Papa con crema de pimiento|13
2026-08-27|entrada|Salpicón de pollo|6
2026-08-27|entrada|Ensalada fresca|9
2026-08-27|entrada|Ensalada cocida|16
2026-08-27|entrada|Ensalada blanca|8
2026-08-28|segundo|Pollada|19
2026-08-28|segundo|Pachamanca|7
2026-08-28|segundo|Lomo saltado|11
2026-08-28|segundo|Pollo al vino|4
2026-08-28|segundo|Pollo a la olla|10
2026-08-28|entrada|Papa con crema de pimiento|12
2026-08-28|entrada|Salpicón de pollo|13
2026-08-28|entrada|Ensalada fresca|9
2026-08-28|entrada|Ensalada cocida|8
2026-08-28|entrada|Ensalada blanca|9
2026-08-29|segundo|Olluquito|8
2026-08-29|segundo|Pollo a la olla|14
2026-08-29|segundo|Arroz con pollo|9
2026-08-29|segundo|Cau cau|2
2026-08-29|segundo|Pollo salteado|5
2026-08-29|entrada|Papa con crema de pimiento|6
2026-08-29|entrada|Salpicón de pollo|6
2026-08-29|entrada|Ensalada fresca|7
2026-08-29|entrada|Ensalada cocida|8
2026-08-29|entrada|Ensalada blanca|11
2026-08-31|segundo|Estofado de pollo|2
2026-08-31|segundo|Tallarín rojo|1
2026-08-31|segundo|Arroz con pollo|14
2026-08-31|segundo|Pollo al vino|4
2026-08-31|segundo|Lomo saltado|11
2026-08-31|entrada|Papa a la huancaína|7
2026-08-31|entrada|Ocopa|6
2026-08-31|entrada|Huevo a la rusa|12
2026-08-31|entrada|Ensalada rusa|2
2026-08-31|entrada|Tequeños|5
2026-09-01|segundo|Olluquito|4
2026-09-01|segundo|Pollo oriental|5
2026-09-01|segundo|Pollada|4
2026-09-01|segundo|Arroz con pollo|10
2026-09-01|segundo|Pollo a la olla|13
2026-09-01|entrada|Papa a la huancaína|8
2026-09-01|entrada|Ocopa|7
2026-09-01|entrada|Huevo a la rusa|5
2026-09-01|entrada|Ensalada rusa|7
2026-09-01|entrada|Tequeños|9
2026-09-02|segundo|Lomo saltado|11
2026-09-02|segundo|Pollo a la olla|14
2026-09-02|segundo|Pollo salteado|4
2026-09-02|segundo|Pollo al vino|6
2026-09-02|segundo|Pollada|15
2026-09-02|entrada|Papa a la huancaína|12
2026-09-02|entrada|Ocopa|9
2026-09-02|entrada|Huevo a la rusa|14
2026-09-02|entrada|Ensalada rusa|6
2026-09-02|entrada|Tequeños|9
2026-09-03|segundo|Arroz con pollo|8
2026-09-03|segundo|Tallarín rojo|7
2026-09-03|segundo|Estofado de pollo|4
2026-09-03|segundo|Pollada|15
2026-09-03|segundo|Lomo saltado|8
2026-09-03|entrada|Papa a la huancaína|9
2026-09-03|entrada|Ocopa|4
2026-09-03|entrada|Huevo a la rusa|11
2026-09-03|entrada|Ensalada rusa|7
2026-09-03|entrada|Tequeños|11
2026-09-04|segundo|Lomo saltado|14
2026-09-04|segundo|Pollo a la olla|7
2026-09-04|segundo|Mondonguito|4
2026-09-04|segundo|Arroz con pollo|11
2026-09-04|segundo|Pollo oriental|6
2026-09-04|entrada|Papa a la huancaína|5
2026-09-04|entrada|Ocopa|10
2026-09-04|entrada|Huevo a la rusa|17
2026-09-04|entrada|Ensalada rusa|6
2026-09-04|entrada|Tequeños|4
2026-09-05|segundo|Tallarín rojo|4
2026-09-05|segundo|Pollada|18
2026-09-05|segundo|Pollo a la olla|17
2026-09-05|segundo|Pollo al vino|5
2026-09-05|segundo|Pachamanca|11
2026-09-05|entrada|Papa a la huancaína|10
2026-09-05|entrada|Ocopa|12
2026-09-05|entrada|Huevo a la rusa|8
2026-09-05|entrada|Ensalada rusa|11
2026-09-05|entrada|Tequeños|14
2026-09-07|segundo|Arroz con pollo|17
2026-09-07|segundo|Pachamanca|4
2026-09-07|segundo|Lomo saltado|6
2026-09-07|segundo|Pollo salteado|3
2026-09-07|segundo|Tallarín rojo|1
2026-09-07|entrada|Papa con crema de pimiento|3
2026-09-07|entrada|Salpicón de pollo|9
2026-09-07|entrada|Ensalada fresca|8
2026-09-07|entrada|Ensalada cocida|6
2026-09-07|entrada|Ensalada blanca|5
2026-09-08|segundo|Mondonguito|5
2026-09-08|segundo|Pollo a la olla|9
2026-09-08|segundo|Lomo saltado|14
2026-09-08|segundo|Cau cau|4
2026-09-08|segundo|Tallarín verde con pollo|8
2026-09-08|entrada|Papa con crema de pimiento|11
2026-09-08|entrada|Salpicón de pollo|10
2026-09-08|entrada|Ensalada fresca|4
2026-09-08|entrada|Ensalada cocida|7
2026-09-08|entrada|Ensalada blanca|8
2026-09-09|segundo|Estofado de pollo|3
2026-09-09|segundo|Pollo a la olla|12
2026-09-09|segundo|Pollada|13
2026-09-09|segundo|Cau cau|4
2026-09-09|segundo|Tallarín rojo|4
2026-09-09|entrada|Papa con crema de pimiento|12
2026-09-09|entrada|Salpicón de pollo|7
2026-09-09|entrada|Ensalada fresca|4
2026-09-09|entrada|Ensalada cocida|5
2026-09-09|entrada|Ensalada blanca|8
2026-09-10|segundo|Arroz con pollo|10
2026-09-10|segundo|Escabeche de pollo|4
2026-09-10|segundo|Pollada|13
2026-09-10|segundo|Pollo a la olla|12
2026-09-10|segundo|Estofado de pollo|6
2026-09-10|entrada|Papa con crema de pimiento|7
2026-09-10|entrada|Salpicón de pollo|12
2026-09-10|entrada|Ensalada fresca|13
2026-09-10|entrada|Ensalada cocida|8
2026-09-10|entrada|Ensalada blanca|5
2026-09-11|segundo|Mondonguito|7
2026-09-11|segundo|Tallarín verde con pollo|9
2026-09-11|segundo|Arroz con pollo|19
2026-09-11|segundo|Pollo al vino|11
2026-09-11|segundo|Pachamanca|9
2026-09-11|entrada|Papa con crema de pimiento|8
2026-09-11|entrada|Salpicón de pollo|16
2026-09-11|entrada|Ensalada fresca|11
2026-09-11|entrada|Ensalada cocida|15
2026-09-11|entrada|Ensalada blanca|5
2026-09-12|segundo|Pollo oriental|6
2026-09-12|segundo|Arroz con pollo|15
2026-09-12|segundo|Estofado de pollo|7
2026-09-12|segundo|Olluquito|1
2026-09-12|segundo|Lomo saltado|18
2026-09-12|entrada|Papa con crema de pimiento|10
2026-09-12|entrada|Salpicón de pollo|10
2026-09-12|entrada|Ensalada fresca|8
2026-09-12|entrada|Ensalada cocida|9
2026-09-12|entrada|Ensalada blanca|10
2026-09-14|segundo|Pollo a la olla|7
2026-09-14|segundo|Arroz con pollo|8
2026-09-14|segundo|Pachamanca|4
2026-09-14|segundo|Escabeche de pollo|3
2026-09-14|segundo|Pollada|9
2026-09-14|entrada|Papa a la huancaína|6
2026-09-14|entrada|Ocopa|5
2026-09-14|entrada|Huevo a la rusa|7
2026-09-14|entrada|Ensalada rusa|3
2026-09-14|entrada|Tequeños|10
2026-09-15|segundo|Pollo oriental|7
2026-09-15|segundo|Estofado de pollo|6
2026-09-15|segundo|Lomo saltado|9
2026-09-15|segundo|Pollo a la olla|16
2026-09-15|segundo|Pollo salteado|9
2026-09-15|entrada|Papa a la huancaína|9
2026-09-15|entrada|Ocopa|12
2026-09-15|entrada|Huevo a la rusa|8
2026-09-15|entrada|Ensalada rusa|9
2026-09-15|entrada|Tequeños|9
2026-09-16|segundo|Arroz con pollo|14
2026-09-16|segundo|Escabeche de pollo|9
2026-09-16|segundo|Pollo a la olla|9
2026-09-16|segundo|Cau cau|10
2026-09-16|segundo|Pollo al vino|10
2026-09-16|entrada|Papa a la huancaína|7
2026-09-16|entrada|Ocopa|14
2026-09-16|entrada|Huevo a la rusa|10
2026-09-16|entrada|Ensalada rusa|5
2026-09-16|entrada|Tequeños|16
2026-09-17|segundo|Arroz con pollo|13
2026-09-17|segundo|Mondonguito|5
2026-09-17|segundo|Escabeche de pollo|4
2026-09-17|segundo|Pachamanca|3
2026-09-17|segundo|Lomo saltado|14
2026-09-17|entrada|Papa a la huancaína|10
2026-09-17|entrada|Ocopa|8
2026-09-17|entrada|Huevo a la rusa|5
2026-09-17|entrada|Ensalada rusa|10
2026-09-17|entrada|Tequeños|6
2026-09-18|segundo|Lomo saltado|20
2026-09-18|segundo|Estofado de pollo|4
2026-09-18|segundo|Pollo al vino|7
2026-09-18|segundo|Pollada|12
2026-09-18|segundo|Escabeche de pollo|8
2026-09-18|entrada|Papa a la huancaína|9
2026-09-18|entrada|Ocopa|11
2026-09-18|entrada|Huevo a la rusa|10
2026-09-18|entrada|Ensalada rusa|7
2026-09-18|entrada|Tequeños|14
2026-09-19|segundo|Lomo saltado|8
2026-09-19|segundo|Pollo a la olla|15
2026-09-19|segundo|Pollo oriental|8
2026-09-19|segundo|Mondonguito|9
2026-09-19|segundo|Pollada|15
2026-09-19|entrada|Papa a la huancaína|11
2026-09-19|entrada|Ocopa|7
2026-09-19|entrada|Huevo a la rusa|10
2026-09-19|entrada|Ensalada rusa|15
2026-09-19|entrada|Tequeños|12
2026-09-21|segundo|Escabeche de pollo|5
2026-09-21|segundo|Tallarín verde con pollo|3
2026-09-21|segundo|Pollada|9
2026-09-21|segundo|Arroz con pollo|9
2026-09-21|segundo|Pollo a la olla|11
2026-09-21|entrada|Papa con crema de pimiento|7
2026-09-21|entrada|Salpicón de pollo|9
2026-09-21|entrada|Ensalada fresca|8
2026-09-21|entrada|Ensalada cocida|6
2026-09-21|entrada|Ensalada blanca|7
2026-09-22|segundo|Pollada|9
2026-09-22|segundo|Arroz con pollo|6
2026-09-22|segundo|Pachamanca|7
2026-09-22|segundo|Pollo oriental|6
2026-09-22|segundo|Pollo a la olla|6
2026-09-22|entrada|Papa con crema de pimiento|7
2026-09-22|entrada|Salpicón de pollo|6
2026-09-22|entrada|Ensalada fresca|5
2026-09-22|entrada|Ensalada cocida|7
2026-09-22|entrada|Ensalada blanca|9
2026-09-23|segundo|Pollo oriental|6
2026-09-23|segundo|Pollada|10
2026-09-23|segundo|Pachamanca|5
2026-09-23|segundo|Cau cau|2
2026-09-23|segundo|Pollo a la olla|16
2026-09-23|entrada|Papa con crema de pimiento|9
2026-09-23|entrada|Salpicón de pollo|9
2026-09-23|entrada|Ensalada fresca|7
2026-09-23|entrada|Ensalada cocida|5
2026-09-23|entrada|Ensalada blanca|9
2026-09-24|segundo|Pollo oriental|12
2026-09-24|segundo|Mondonguito|12
2026-09-24|segundo|Cau cau|3
2026-09-24|segundo|Pollo al vino|8
2026-09-24|segundo|Tallarín verde con pollo|3
2026-09-24|entrada|Papa con crema de pimiento|5
2026-09-24|entrada|Salpicón de pollo|6
2026-09-24|entrada|Ensalada fresca|5
2026-09-24|entrada|Ensalada cocida|12
2026-09-24|entrada|Ensalada blanca|10
2026-09-25|segundo|Pollo a la olla|10
2026-09-25|segundo|Tallarín verde con pollo|9
2026-09-25|segundo|Lomo saltado|13
2026-09-25|segundo|Arroz con pollo|8
2026-09-25|segundo|Pachamanca|10
2026-09-25|entrada|Papa con crema de pimiento|8
2026-09-25|entrada|Salpicón de pollo|16
2026-09-25|entrada|Ensalada fresca|13
2026-09-25|entrada|Ensalada cocida|9
2026-09-25|entrada|Ensalada blanca|4
2026-09-26|segundo|Lomo saltado|11
2026-09-26|segundo|Estofado de pollo|4
2026-09-26|segundo|Escabeche de pollo|5
2026-09-26|segundo|Arroz con pollo|13
2026-09-26|segundo|Pollo al vino|8
2026-09-26|entrada|Papa con crema de pimiento|10
2026-09-26|entrada|Salpicón de pollo|10
2026-09-26|entrada|Ensalada fresca|10
2026-09-26|entrada|Ensalada cocida|4
2026-09-26|entrada|Ensalada blanca|7
2026-09-28|segundo|Pachamanca|8
2026-09-28|segundo|Pollada|11
2026-09-28|segundo|Pollo oriental|7
2026-09-28|segundo|Pollo a la olla|11
2026-09-28|segundo|Mondonguito|7
2026-09-28|entrada|Papa a la huancaína|6
2026-09-28|entrada|Ocopa|8
2026-09-28|entrada|Huevo a la rusa|9
2026-09-28|entrada|Ensalada rusa|12
2026-09-28|entrada|Tequeños|9
2026-09-29|segundo|Pollada|11
2026-09-29|segundo|Pollo salteado|7
2026-09-29|segundo|Pachamanca|7
2026-09-29|segundo|Arroz con pollo|6
2026-09-29|segundo|Lomo saltado|11
2026-09-29|entrada|Papa a la huancaína|9
2026-09-29|entrada|Ocopa|9
2026-09-29|entrada|Huevo a la rusa|8
2026-09-29|entrada|Ensalada rusa|7
2026-09-29|entrada|Tequeños|9
2026-09-30|segundo|Pollada|18
2026-09-30|segundo|Pachamanca|8
2026-09-30|segundo|Pollo a la olla|11
2026-09-30|segundo|Tallarín rojo|9
2026-09-30|segundo|Olluquito|3
2026-09-30|entrada|Papa a la huancaína|14
2026-09-30|entrada|Ocopa|10
2026-09-30|entrada|Huevo a la rusa|7
2026-09-30|entrada|Ensalada rusa|8
2026-09-30|entrada|Tequeños|10
2026-10-01|segundo|Pollada|12
2026-10-01|segundo|Pollo a la olla|12
2026-10-01|segundo|Pollo al vino|5
2026-10-01|segundo|Pollo salteado|5
2026-10-01|segundo|Tallarín rojo|10
2026-10-01|entrada|Papa a la huancaína|4
2026-10-01|entrada|Ocopa|10
2026-10-01|entrada|Huevo a la rusa|10
2026-10-01|entrada|Ensalada rusa|10
2026-10-01|entrada|Tequeños|10
2026-10-02|segundo|Pachamanca|14
2026-10-02|segundo|Pollada|13
2026-10-02|segundo|Tallarín verde con pollo|5
2026-10-02|segundo|Cau cau|7
2026-10-02|segundo|Estofado de pollo|9
2026-10-02|entrada|Papa a la huancaína|6
2026-10-02|entrada|Ocopa|10
2026-10-02|entrada|Huevo a la rusa|11
2026-10-02|entrada|Ensalada rusa|5
2026-10-02|entrada|Tequeños|16
2026-10-03|segundo|Mondonguito|7
2026-10-03|segundo|Arroz con pollo|17
2026-10-03|segundo|Tallarín verde con pollo|10
2026-10-03|segundo|Pollo oriental|4
2026-10-03|segundo|Lomo saltado|17
2026-10-03|entrada|Papa a la huancaína|15
2026-10-03|entrada|Ocopa|9
2026-10-03|entrada|Huevo a la rusa|6
2026-10-03|entrada|Ensalada rusa|12
2026-10-03|entrada|Tequeños|13
2026-10-05|segundo|Lomo saltado|6
2026-10-05|segundo|Olluquito|4
2026-10-05|segundo|Arroz con pollo|11
2026-10-05|segundo|Pollo al vino|7
2026-10-05|segundo|Estofado de pollo|11
2026-10-05|entrada|Papa con crema de pimiento|12
2026-10-05|entrada|Salpicón de pollo|12
2026-10-05|entrada|Ensalada fresca|6
2026-10-05|entrada|Ensalada cocida|4
2026-10-05|entrada|Ensalada blanca|5
2026-10-06|segundo|Pollo al vino|6
2026-10-06|segundo|Lomo saltado|10
2026-10-06|segundo|Tallarín rojo|6
2026-10-06|segundo|Pollo a la olla|10
2026-10-06|segundo|Pollada|6
2026-10-06|entrada|Papa con crema de pimiento|5
2026-10-06|entrada|Salpicón de pollo|14
2026-10-06|entrada|Ensalada fresca|8
2026-10-06|entrada|Ensalada cocida|5
2026-10-06|entrada|Ensalada blanca|6
2026-10-07|segundo|Tallarín verde con pollo|9
2026-10-07|segundo|Pollo a la olla|13
2026-10-07|segundo|Pollada|11
2026-10-07|segundo|Arroz con pollo|14
2026-10-07|segundo|Tallarín rojo|8
2026-10-07|entrada|Papa con crema de pimiento|8
2026-10-07|entrada|Salpicón de pollo|13
2026-10-07|entrada|Ensalada fresca|14
2026-10-07|entrada|Ensalada cocida|6
2026-10-07|entrada|Ensalada blanca|14
2026-10-08|segundo|Pollo a la olla|12
2026-10-08|segundo|Arroz con pollo|14
2026-10-08|segundo|Pollada|15
2026-10-08|segundo|Pachamanca|4
2026-10-08|segundo|Escabeche de pollo|4
2026-10-08|entrada|Papa con crema de pimiento|9
2026-10-08|entrada|Salpicón de pollo|11
2026-10-08|entrada|Ensalada fresca|8
2026-10-08|entrada|Ensalada cocida|9
2026-10-08|entrada|Ensalada blanca|12
2026-10-09|segundo|Pollada|14
2026-10-09|segundo|Arroz con pollo|16
2026-10-09|segundo|Tallarín verde con pollo|8
2026-10-09|segundo|Pollo salteado|3
2026-10-09|segundo|Cau cau|2
2026-10-09|entrada|Papa con crema de pimiento|8
2026-10-09|entrada|Salpicón de pollo|11
2026-10-09|entrada|Ensalada fresca|4
2026-10-09|entrada|Ensalada cocida|11
2026-10-09|entrada|Ensalada blanca|9
2026-10-10|segundo|Pollo al vino|6
2026-10-10|segundo|Mondonguito|5
2026-10-10|segundo|Pollo a la olla|17
2026-10-10|segundo|Pollo salteado|9
2026-10-10|segundo|Lomo saltado|11
2026-10-10|entrada|Papa con crema de pimiento|7
2026-10-10|entrada|Salpicón de pollo|10
2026-10-10|entrada|Ensalada fresca|8
2026-10-10|entrada|Ensalada cocida|9
2026-10-10|entrada|Ensalada blanca|14
2026-10-12|segundo|Pollada|15
2026-10-12|segundo|Estofado de pollo|7
2026-10-12|segundo|Escabeche de pollo|4
2026-10-12|segundo|Pollo a la olla|9
2026-10-12|segundo|Cau cau|2
2026-10-12|entrada|Papa a la huancaína|6
2026-10-12|entrada|Ocopa|8
2026-10-12|entrada|Huevo a la rusa|6
2026-10-12|entrada|Ensalada rusa|7
2026-10-12|entrada|Tequeños|10
2026-10-13|segundo|Mondonguito|6
2026-10-13|segundo|Pollo a la olla|15
2026-10-13|segundo|Pollada|11
2026-10-13|segundo|Arroz con pollo|14
2026-10-13|segundo|Cau cau|7
2026-10-13|entrada|Papa a la huancaína|11
2026-10-13|entrada|Ocopa|9
2026-10-13|entrada|Huevo a la rusa|13
2026-10-13|entrada|Ensalada rusa|10
2026-10-13|entrada|Tequeños|10
2026-10-14|segundo|Pollada|9
2026-10-14|segundo|Lomo saltado|11
2026-10-14|segundo|Arroz con pollo|15
2026-10-14|segundo|Pollo a la olla|10
2026-10-14|segundo|Tallarín rojo|4
2026-10-14|entrada|Papa a la huancaína|11
2026-10-14|entrada|Ocopa|11
2026-10-14|entrada|Huevo a la rusa|10
2026-10-14|entrada|Ensalada rusa|13
2026-10-14|entrada|Tequeños|4
2026-10-15|segundo|Pollo a la olla|11
2026-10-15|segundo|Olluquito|4
2026-10-15|segundo|Tallarín verde con pollo|13
2026-10-15|segundo|Lomo saltado|20
2026-10-15|segundo|Cau cau|7
2026-10-15|entrada|Papa a la huancaína|12
2026-10-15|entrada|Ocopa|13
2026-10-15|entrada|Huevo a la rusa|11
2026-10-15|entrada|Ensalada rusa|8
2026-10-15|entrada|Tequeños|11
2026-10-16|segundo|Pollo oriental|5
2026-10-16|segundo|Cau cau|7
2026-10-16|segundo|Lomo saltado|14
2026-10-16|segundo|Arroz con pollo|9
2026-10-16|segundo|Pollo salteado|7
2026-10-16|entrada|Papa a la huancaína|2
2026-10-16|entrada|Ocopa|7
2026-10-16|entrada|Huevo a la rusa|15
2026-10-16|entrada|Ensalada rusa|10
2026-10-16|entrada|Tequeños|8
2026-10-17|segundo|Cau cau|5
2026-10-17|segundo|Lomo saltado|13
2026-10-17|segundo|Pollada|12
2026-10-17|segundo|Pollo salteado|9
2026-10-17|segundo|Arroz con pollo|9
2026-10-17|entrada|Papa a la huancaína|18
2026-10-17|entrada|Ocopa|7
2026-10-17|entrada|Huevo a la rusa|8
2026-10-17|entrada|Ensalada rusa|3
2026-10-17|entrada|Tequeños|12
2026-10-19|segundo|Pachamanca|10
2026-10-19|segundo|Pollo oriental|2
2026-10-19|segundo|Pollo a la olla|9
2026-10-19|segundo|Pollada|12
2026-10-19|segundo|Tallarín rojo|8
2026-10-19|entrada|Papa con crema de pimiento|9
2026-10-19|entrada|Salpicón de pollo|11
2026-10-19|entrada|Ensalada fresca|10
2026-10-19|entrada|Ensalada cocida|9
2026-10-19|entrada|Ensalada blanca|2
2026-10-20|segundo|Tallarín verde con pollo|6
2026-10-20|segundo|Pollo a la olla|16
2026-10-20|segundo|Escabeche de pollo|4
2026-10-20|segundo|Arroz con pollo|10
2026-10-20|segundo|Pollada|9
2026-10-20|entrada|Papa con crema de pimiento|3
2026-10-20|entrada|Salpicón de pollo|9
2026-10-20|entrada|Ensalada fresca|8
2026-10-20|entrada|Ensalada cocida|11
2026-10-20|entrada|Ensalada blanca|14
2026-10-21|segundo|Pollo a la olla|23
2026-10-21|segundo|Escabeche de pollo|10
2026-10-21|segundo|Estofado de pollo|4
2026-10-21|segundo|Pachamanca|11
2026-10-21|segundo|Olluquito|7
2026-10-21|entrada|Papa con crema de pimiento|12
2026-10-21|entrada|Salpicón de pollo|15
2026-10-21|entrada|Ensalada fresca|7
2026-10-21|entrada|Ensalada cocida|14
2026-10-21|entrada|Ensalada blanca|7
2026-10-22|segundo|Pollada|13
2026-10-22|segundo|Pollo a la olla|12
2026-10-22|segundo|Pollo salteado|3
2026-10-22|segundo|Arroz con pollo|10
2026-10-22|segundo|Tallarín rojo|4
2026-10-22|entrada|Papa con crema de pimiento|10
2026-10-22|entrada|Salpicón de pollo|8
2026-10-22|entrada|Ensalada fresca|9
2026-10-22|entrada|Ensalada cocida|10
2026-10-22|entrada|Ensalada blanca|5
2026-10-23|segundo|Pollo al vino|6
2026-10-23|segundo|Tallarín verde con pollo|9
2026-10-23|segundo|Estofado de pollo|7
2026-10-23|segundo|Pollada|17
2026-10-23|segundo|Arroz con pollo|8
2026-10-23|entrada|Papa con crema de pimiento|8
2026-10-23|entrada|Salpicón de pollo|11
2026-10-23|entrada|Ensalada fresca|7
2026-10-23|entrada|Ensalada cocida|8
2026-10-23|entrada|Ensalada blanca|13
2026-10-24|segundo|Tallarín rojo|11
2026-10-24|segundo|Mondonguito|8
2026-10-24|segundo|Escabeche de pollo|8
2026-10-24|segundo|Tallarín verde con pollo|7
2026-10-24|segundo|Cau cau|9
2026-10-24|entrada|Papa con crema de pimiento|14
2026-10-24|entrada|Salpicón de pollo|6
2026-10-24|entrada|Ensalada fresca|7
2026-10-24|entrada|Ensalada cocida|9
2026-10-24|entrada|Ensalada blanca|7
2026-10-26|segundo|Tallarín rojo|5
2026-10-26|segundo|Pollada|13
2026-10-26|segundo|Mondonguito|2
2026-10-26|segundo|Pollo oriental|6
2026-10-26|segundo|Lomo saltado|13
2026-10-26|entrada|Papa a la huancaína|10
2026-10-26|entrada|Ocopa|5
2026-10-26|entrada|Huevo a la rusa|9
2026-10-26|entrada|Ensalada rusa|9
2026-10-26|entrada|Tequeños|6
2026-10-27|segundo|Pachamanca|5
2026-10-27|segundo|Pollo a la olla|9
2026-10-27|segundo|Estofado de pollo|6
2026-10-27|segundo|Arroz con pollo|6
2026-10-27|segundo|Pollada|7
2026-10-27|entrada|Papa a la huancaína|4
2026-10-27|entrada|Ocopa|6
2026-10-27|entrada|Huevo a la rusa|6
2026-10-27|entrada|Ensalada rusa|10
2026-10-27|entrada|Tequeños|7
2026-10-28|segundo|Pachamanca|8
2026-10-28|segundo|Escabeche de pollo|6
2026-10-28|segundo|Arroz con pollo|12
2026-10-28|segundo|Pollo oriental|6
2026-10-28|segundo|Pollada|13
2026-10-28|entrada|Papa a la huancaína|8
2026-10-28|entrada|Ocopa|12
2026-10-28|entrada|Huevo a la rusa|4
2026-10-28|entrada|Ensalada rusa|9
2026-10-28|entrada|Tequeños|12
2026-10-29|segundo|Arroz con pollo|11
2026-10-29|segundo|Pollada|13
2026-10-29|segundo|Pollo oriental|6
2026-10-29|segundo|Pollo a la olla|15
2026-10-29|segundo|Pollo salteado|5
2026-10-29|entrada|Papa a la huancaína|11
2026-10-29|entrada|Ocopa|8
2026-10-29|entrada|Huevo a la rusa|12
2026-10-29|entrada|Ensalada rusa|9
2026-10-29|entrada|Tequeños|10
2026-10-30|segundo|Pollo al vino|10
2026-10-30|segundo|Cau cau|5
2026-10-30|segundo|Pachamanca|10
2026-10-30|segundo|Lomo saltado|20
2026-10-30|segundo|Tallarín verde con pollo|9
2026-10-30|entrada|Papa a la huancaína|9
2026-10-30|entrada|Ocopa|9
2026-10-30|entrada|Huevo a la rusa|9
2026-10-30|entrada|Ensalada rusa|10
2026-10-30|entrada|Tequeños|17
2026-10-31|segundo|Pollo a la olla|11
2026-10-31|segundo|Pollada|19
2026-10-31|segundo|Cau cau|4
2026-10-31|segundo|Lomo saltado|11
2026-10-31|segundo|Olluquito|3
2026-10-31|entrada|Papa a la huancaína|8
2026-10-31|entrada|Ocopa|8
2026-10-31|entrada|Huevo a la rusa|8
2026-10-31|entrada|Ensalada rusa|10
2026-10-31|entrada|Tequeños|14$csv$;

  -- Menú planificado del caso: fecha|segundos separados por ;|entradas separadas por ;
  v_plan constant text := $csv$2026-05-04|Pollada;Pollo salteado;Escabeche de pollo;Lomo saltado;Pollo al vino|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-05-05|Escabeche de pollo;Lomo saltado;Arroz con pollo;Tallarín rojo;Pollo salteado|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-05-06|Estofado de pollo;Tallarín verde con pollo;Lomo saltado;Cau cau;Arroz con pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-05-07|Pachamanca;Tallarín rojo;Pollo salteado;Lomo saltado;Escabeche de pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-05-08|Mondonguito;Olluquito;Pollo a la olla;Lomo saltado;Pachamanca|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-05-09|Arroz con pollo;Pollo oriental;Escabeche de pollo;Pollo a la olla;Pollada|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-05-11|Pollo salteado;Tallarín rojo;Mondonguito;Arroz con pollo;Tallarín verde con pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-05-12|Pollo salteado;Lomo saltado;Pollo oriental;Pollada;Arroz con pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-05-13|Pollada;Pollo salteado;Estofado de pollo;Escabeche de pollo;Tallarín verde con pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-05-14|Cau cau;Pollada;Lomo saltado;Pollo a la olla;Tallarín rojo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-05-15|Tallarín verde con pollo;Lomo saltado;Arroz con pollo;Estofado de pollo;Pollo a la olla|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-05-16|Pollo al vino;Pollada;Estofado de pollo;Arroz con pollo;Pollo oriental|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-05-18|Tallarín rojo;Mondonguito;Pollada;Arroz con pollo;Lomo saltado|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-05-19|Pollada;Tallarín rojo;Arroz con pollo;Lomo saltado;Pollo a la olla|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-05-20|Arroz con pollo;Tallarín verde con pollo;Olluquito;Tallarín rojo;Mondonguito|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-05-21|Olluquito;Escabeche de pollo;Pollada;Pollo a la olla;Arroz con pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-05-22|Olluquito;Tallarín verde con pollo;Tallarín rojo;Lomo saltado;Estofado de pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-05-23|Lomo saltado;Tallarín verde con pollo;Pollo a la olla;Arroz con pollo;Pollo salteado|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-05-25|Lomo saltado;Mondonguito;Pachamanca;Tallarín rojo;Pollo a la olla|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-05-26|Lomo saltado;Escabeche de pollo;Pollo a la olla;Pollada;Pollo al vino|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-05-27|Lomo saltado;Pollo oriental;Tallarín rojo;Pachamanca;Arroz con pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-05-28|Escabeche de pollo;Cau cau;Mondonguito;Pollada;Pollo salteado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-05-29|Pollo a la olla;Pollo salteado;Arroz con pollo;Escabeche de pollo;Pollo oriental|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-05-30|Lomo saltado;Pollo a la olla;Pollo al vino;Escabeche de pollo;Cau cau|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-06-01|Cau cau;Tallarín verde con pollo;Pollada;Pachamanca;Lomo saltado|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-06-02|Lomo saltado;Pollo a la olla;Pollo salteado;Arroz con pollo;Estofado de pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-06-03|Pollo a la olla;Tallarín verde con pollo;Escabeche de pollo;Pollo salteado;Pollo al vino|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-06-04|Pollada;Estofado de pollo;Arroz con pollo;Lomo saltado;Tallarín verde con pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-06-05|Cau cau;Pollo a la olla;Pollada;Pollo salteado;Arroz con pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-06-06|Pollo oriental;Pollo a la olla;Lomo saltado;Arroz con pollo;Mondonguito|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-06-08|Pollo a la olla;Cau cau;Escabeche de pollo;Pollo al vino;Pollada|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-06-09|Pollo al vino;Arroz con pollo;Mondonguito;Pollo a la olla;Lomo saltado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-06-10|Escabeche de pollo;Tallarín verde con pollo;Tallarín rojo;Pollada;Pollo oriental|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-06-11|Pollo al vino;Pollada;Olluquito;Pachamanca;Tallarín rojo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-06-12|Lomo saltado;Tallarín rojo;Pollo al vino;Pollo a la olla;Tallarín verde con pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-06-13|Pachamanca;Lomo saltado;Escabeche de pollo;Olluquito;Pollo oriental|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-06-15|Pollada;Pollo salteado;Lomo saltado;Tallarín verde con pollo;Mondonguito|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-06-16|Mondonguito;Pollo a la olla;Tallarín rojo;Pachamanca;Lomo saltado|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-06-17|Pollo al vino;Pollo salteado;Escabeche de pollo;Estofado de pollo;Arroz con pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-06-18|Tallarín verde con pollo;Cau cau;Mondonguito;Pollo oriental;Pollada|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-06-19|Pollada;Estofado de pollo;Mondonguito;Tallarín rojo;Escabeche de pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-06-20|Olluquito;Pollo a la olla;Arroz con pollo;Mondonguito;Cau cau|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-06-22|Escabeche de pollo;Pachamanca;Tallarín verde con pollo;Tallarín rojo;Estofado de pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-06-23|Pachamanca;Tallarín rojo;Pollo oriental;Lomo saltado;Pollo a la olla|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-06-24|Pollo a la olla;Mondonguito;Tallarín rojo;Estofado de pollo;Pollo salteado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-06-25|Pollo salteado;Tallarín rojo;Pollo a la olla;Pollada;Lomo saltado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-06-26|Estofado de pollo;Pollada;Tallarín rojo;Pollo al vino;Pollo oriental|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-06-27|Mondonguito;Tallarín rojo;Pollo salteado;Cau cau;Pollada|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-06-29|Tallarín verde con pollo;Pachamanca;Cau cau;Pollo salteado;Pollo oriental|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-06-30|Escabeche de pollo;Pollada;Olluquito;Pachamanca;Lomo saltado|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-01|Pollo al vino;Mondonguito;Olluquito;Arroz con pollo;Cau cau|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-02|Pachamanca;Pollo a la olla;Tallarín verde con pollo;Lomo saltado;Pollo salteado|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-03|Pollo salteado;Tallarín verde con pollo;Escabeche de pollo;Pollo a la olla;Arroz con pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-04|Pollo al vino;Pachamanca;Lomo saltado;Pollo salteado;Tallarín verde con pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-06|Tallarín verde con pollo;Pollo a la olla;Tallarín rojo;Estofado de pollo;Arroz con pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-07-07|Tallarín rojo;Escabeche de pollo;Tallarín verde con pollo;Lomo saltado;Pollo al vino|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-07-08|Pollo a la olla;Cau cau;Mondonguito;Lomo saltado;Olluquito|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-07-09|Lomo saltado;Escabeche de pollo;Mondonguito;Tallarín verde con pollo;Pachamanca|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-07-10|Escabeche de pollo;Pachamanca;Lomo saltado;Pollo salteado;Cau cau|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-07-11|Arroz con pollo;Tallarín rojo;Lomo saltado;Pollo a la olla;Pachamanca|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-07-13|Pollada;Mondonguito;Lomo saltado;Arroz con pollo;Estofado de pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-14|Tallarín verde con pollo;Pollada;Arroz con pollo;Estofado de pollo;Cau cau|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-15|Arroz con pollo;Escabeche de pollo;Estofado de pollo;Pollo a la olla;Pollo oriental|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-16|Pollo al vino;Lomo saltado;Tallarín rojo;Pollo salteado;Pollo a la olla|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-17|Arroz con pollo;Tallarín verde con pollo;Pollo a la olla;Pollo oriental;Pollo al vino|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-18|Escabeche de pollo;Tallarín verde con pollo;Pollo a la olla;Mondonguito;Pollada|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-20|Pollo al vino;Pollo oriental;Estofado de pollo;Arroz con pollo;Pollo a la olla|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-07-21|Pollada;Olluquito;Lomo saltado;Tallarín rojo;Pollo a la olla|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-07-22|Pollada;Arroz con pollo;Estofado de pollo;Pollo a la olla;Lomo saltado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-07-23|Pollo al vino;Escabeche de pollo;Pollo oriental;Pachamanca;Arroz con pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-07-24|Escabeche de pollo;Mondonguito;Pollo salteado;Pollo al vino;Cau cau|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-07-25|Pollo al vino;Pollada;Pachamanca;Pollo oriental;Escabeche de pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-07-27|Tallarín verde con pollo;Pollo a la olla;Escabeche de pollo;Arroz con pollo;Pollada|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-28|Pollo al vino;Lomo saltado;Pollo oriental;Pollada;Estofado de pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-29|Pachamanca;Pollo salteado;Pollada;Lomo saltado;Estofado de pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-30|Pollo oriental;Arroz con pollo;Pollo a la olla;Pachamanca;Lomo saltado|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-07-31|Arroz con pollo;Tallarín rojo;Tallarín verde con pollo;Pachamanca;Pollada|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-01|Escabeche de pollo;Tallarín verde con pollo;Pachamanca;Estofado de pollo;Mondonguito|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-03|Pollo salteado;Pollada;Estofado de pollo;Tallarín rojo;Lomo saltado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-08-04|Estofado de pollo;Arroz con pollo;Pollo salteado;Pollo a la olla;Pollada|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-08-05|Lomo saltado;Estofado de pollo;Escabeche de pollo;Pollo oriental;Arroz con pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-08-06|Pollo salteado;Cau cau;Pollo al vino;Mondonguito;Estofado de pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-08-07|Pollada;Pollo al vino;Pollo oriental;Mondonguito;Lomo saltado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-08-08|Estofado de pollo;Cau cau;Pollo salteado;Pollada;Tallarín verde con pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-08-10|Escabeche de pollo;Pollada;Arroz con pollo;Lomo saltado;Tallarín verde con pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-11|Pollo al vino;Pollo salteado;Cau cau;Pollada;Estofado de pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-12|Pollo oriental;Mondonguito;Arroz con pollo;Escabeche de pollo;Pollo al vino|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-13|Pollada;Pollo oriental;Tallarín verde con pollo;Estofado de pollo;Pollo al vino|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-14|Pollo a la olla;Escabeche de pollo;Pollo salteado;Pollada;Tallarín rojo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-15|Pollo al vino;Mondonguito;Pollo a la olla;Pollo salteado;Pollada|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-17|Pollo salteado;Olluquito;Tallarín verde con pollo;Cau cau;Tallarín rojo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-08-18|Tallarín verde con pollo;Pollo a la olla;Pachamanca;Lomo saltado;Estofado de pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-08-19|Escabeche de pollo;Cau cau;Estofado de pollo;Pollo a la olla;Lomo saltado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-08-20|Estofado de pollo;Pollo a la olla;Escabeche de pollo;Lomo saltado;Tallarín rojo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-08-21|Pollo a la olla;Cau cau;Pollo al vino;Escabeche de pollo;Arroz con pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-08-22|Pollo oriental;Arroz con pollo;Pollo al vino;Mondonguito;Lomo saltado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-08-24|Lomo saltado;Arroz con pollo;Pollo oriental;Tallarín verde con pollo;Pollo al vino|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-25|Arroz con pollo;Pachamanca;Pollada;Pollo a la olla;Pollo salteado|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-26|Pollada;Escabeche de pollo;Pollo oriental;Arroz con pollo;Tallarín verde con pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-27|Estofado de pollo;Tallarín rojo;Escabeche de pollo;Pollada;Pachamanca|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-28|Pollada;Pachamanca;Lomo saltado;Pollo al vino;Pollo a la olla|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-29|Olluquito;Pollo a la olla;Arroz con pollo;Cau cau;Pollo salteado|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-08-31|Estofado de pollo;Tallarín rojo;Arroz con pollo;Pollo al vino;Lomo saltado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-01|Olluquito;Pollo oriental;Pollada;Arroz con pollo;Pollo a la olla|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-02|Lomo saltado;Pollo a la olla;Pollo salteado;Pollo al vino;Pollada|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-03|Arroz con pollo;Tallarín rojo;Estofado de pollo;Pollada;Lomo saltado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-04|Lomo saltado;Pollo a la olla;Mondonguito;Arroz con pollo;Pollo oriental|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-05|Tallarín rojo;Pollada;Pollo a la olla;Pollo al vino;Pachamanca|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-07|Arroz con pollo;Pachamanca;Lomo saltado;Pollo salteado;Tallarín rojo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-09-08|Mondonguito;Pollo a la olla;Lomo saltado;Cau cau;Tallarín verde con pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-09-09|Estofado de pollo;Pollo a la olla;Pollada;Cau cau;Tallarín rojo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-09-10|Arroz con pollo;Escabeche de pollo;Pollada;Pollo a la olla;Estofado de pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-09-11|Mondonguito;Tallarín verde con pollo;Arroz con pollo;Pollo al vino;Pachamanca|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-09-12|Pollo oriental;Arroz con pollo;Estofado de pollo;Olluquito;Lomo saltado|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-09-14|Pollo a la olla;Arroz con pollo;Pachamanca;Escabeche de pollo;Pollada|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-15|Pollo oriental;Estofado de pollo;Lomo saltado;Pollo a la olla;Pollo salteado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-16|Arroz con pollo;Escabeche de pollo;Pollo a la olla;Cau cau;Pollo al vino|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-17|Arroz con pollo;Mondonguito;Escabeche de pollo;Pachamanca;Lomo saltado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-18|Lomo saltado;Estofado de pollo;Pollo al vino;Pollada;Escabeche de pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-19|Lomo saltado;Pollo a la olla;Pollo oriental;Mondonguito;Pollada|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-21|Escabeche de pollo;Tallarín verde con pollo;Pollada;Arroz con pollo;Pollo a la olla|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-09-22|Pollada;Arroz con pollo;Pachamanca;Pollo oriental;Pollo a la olla|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-09-23|Pollo oriental;Pollada;Pachamanca;Cau cau;Pollo a la olla|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-09-24|Pollo oriental;Mondonguito;Cau cau;Pollo al vino;Tallarín verde con pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-09-25|Pollo a la olla;Tallarín verde con pollo;Lomo saltado;Arroz con pollo;Pachamanca|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-09-26|Lomo saltado;Estofado de pollo;Escabeche de pollo;Arroz con pollo;Pollo al vino|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-09-28|Pachamanca;Pollada;Pollo oriental;Pollo a la olla;Mondonguito|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-29|Pollada;Pollo salteado;Pachamanca;Arroz con pollo;Lomo saltado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-09-30|Pollada;Pachamanca;Pollo a la olla;Tallarín rojo;Olluquito|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-01|Pollada;Pollo a la olla;Pollo al vino;Pollo salteado;Tallarín rojo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-02|Pachamanca;Pollada;Tallarín verde con pollo;Cau cau;Estofado de pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-03|Mondonguito;Arroz con pollo;Tallarín verde con pollo;Pollo oriental;Lomo saltado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-05|Lomo saltado;Olluquito;Arroz con pollo;Pollo al vino;Estofado de pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-10-06|Pollo al vino;Lomo saltado;Tallarín rojo;Pollo a la olla;Pollada|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-10-07|Tallarín verde con pollo;Pollo a la olla;Pollada;Arroz con pollo;Tallarín rojo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-10-08|Pollo a la olla;Arroz con pollo;Pollada;Pachamanca;Escabeche de pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-10-09|Pollada;Arroz con pollo;Tallarín verde con pollo;Pollo salteado;Cau cau|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-10-10|Pollo al vino;Mondonguito;Pollo a la olla;Pollo salteado;Lomo saltado|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-10-12|Pollada;Estofado de pollo;Escabeche de pollo;Pollo a la olla;Cau cau|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-13|Mondonguito;Pollo a la olla;Pollada;Arroz con pollo;Cau cau|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-14|Pollada;Lomo saltado;Arroz con pollo;Pollo a la olla;Tallarín rojo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-15|Pollo a la olla;Olluquito;Tallarín verde con pollo;Lomo saltado;Cau cau|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-16|Pollo oriental;Cau cau;Lomo saltado;Arroz con pollo;Pollo salteado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-17|Cau cau;Lomo saltado;Pollada;Pollo salteado;Arroz con pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-19|Pachamanca;Pollo oriental;Pollo a la olla;Pollada;Tallarín rojo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-10-20|Tallarín verde con pollo;Pollo a la olla;Escabeche de pollo;Arroz con pollo;Pollada|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-10-21|Pollo a la olla;Escabeche de pollo;Estofado de pollo;Pachamanca;Olluquito|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-10-22|Pollada;Pollo a la olla;Pollo salteado;Arroz con pollo;Tallarín rojo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-10-23|Pollo al vino;Tallarín verde con pollo;Estofado de pollo;Pollada;Arroz con pollo|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-10-24|Tallarín rojo;Mondonguito;Escabeche de pollo;Tallarín verde con pollo;Cau cau|Papa con crema de pimiento;Salpicón de pollo;Ensalada fresca;Ensalada cocida;Ensalada blanca
2026-10-26|Tallarín rojo;Pollada;Mondonguito;Pollo oriental;Lomo saltado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-27|Pachamanca;Pollo a la olla;Estofado de pollo;Arroz con pollo;Pollada|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-28|Pachamanca;Escabeche de pollo;Arroz con pollo;Pollo oriental;Pollada|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-29|Arroz con pollo;Pollada;Pollo oriental;Pollo a la olla;Pollo salteado|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-30|Pollo al vino;Cau cau;Pachamanca;Lomo saltado;Tallarín verde con pollo|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños
2026-10-31|Pollo a la olla;Pollada;Cau cau;Lomo saltado;Olluquito|Papa a la huancaína;Ocopa;Huevo a la rusa;Ensalada rusa;Tequeños$csv$;
begin
  -- 1) Restaurante: se busca, y si no existe se crea. Nunca se borra.
  select count(*), min(id::text)::uuid into v_n, rest from public.restaurantes where nombre = 'Restaurante Demo';
  if v_n > 1 then
    raise exception 'Hay % restaurantes llamados "Restaurante Demo". Dejar uno solo antes de cargar el seed.', v_n;
  elsif v_n = 0 then
    insert into public.restaurantes (nombre) values ('Restaurante Demo') returning id into rest;
  end if;

  -- 2) Vaciar SOLO los datos de ese restaurante, en un orden que respeta las llaves foráneas
  --    (varias son ON DELETE RESTRICT: no se puede borrar un plato con ventas ni un insumo con recetas,
  --    compras o movimientos). No se toca la fila del restaurante ni perfiles.
  delete from public.movimientos_inventario where restaurante_id = rest;
  delete from public.venta_detalle where venta_id in (select id from public.ventas where restaurante_id = rest);
  delete from public.ventas where restaurante_id = rest;
  delete from public.compras where restaurante_id = rest;
  delete from public.recetas where plato_id in (select id from public.platos where restaurante_id = rest);
  delete from public.menu_planificado where restaurante_id = rest;
  delete from public.platos where restaurante_id = rest;
  delete from public.insumos where restaurante_id = rest;
  delete from public.proveedores where restaurante_id = rest;
  delete from public.gastos where restaurante_id = rest;
  delete from public.gastos_fijos where restaurante_id = rest;
  delete from public.notas_negocio where restaurante_id = rest;
  delete from public.documentos where restaurante_id = rest;     -- memoria vectorial (0010): se rearma con scripts/cargar_memoria_demo.py
  delete from public.acciones_pendientes where restaurante_id = rest;
  delete from public.log_chat where restaurante_id = rest;
  delete from public.lista_compras_eventos where restaurante_id = rest;

  -- 3) Proveedores de ejemplo
  insert into public.proveedores (restaurante_id, nombre, telefono, dias_entrega, lead_time_dias)
    values (rest, 'Carnicería Doña Rosa', '999 111 222', 'lunes, miércoles y viernes', 1) returning id into p1;
  insert into public.proveedores (restaurante_id, nombre, telefono, dias_entrega, lead_time_dias)
    values (rest, 'Mercado Mayorista', '999 333 444', 'todos los días', 1) returning id into p2;
  insert into public.proveedores (restaurante_id, nombre, telefono, dias_entrega, lead_time_dias)
    values (rest, 'Bodega Don Lucho', '999 555 666', 'martes y viernes', 2) returning id into p3;

  -- 4) Insumos (unidad base). costo_unitario = precio por kg o L / 1000 (g y ml) o precio por unidad.
  --    punto_reorden = consumo diario promedio de las últimas 4 semanas del CSV × cada_dias,
  --    redondeado hacia arriba a la presentación de compra (calculado por el generador).
  --    El stock real se fija al final con un ajuste.
  insert into public.insumos (restaurante_id, nombre, unidad, costo_unitario, punto_reorden, presentacion_compra,
                              vida_util_dias, cada_dias, z, proveedor_id, en_recetas) values
    (rest, 'Pollo', 'g', 0.007, 18750, 250, 2, 2, 0.5, p1, true),
    (rest, 'Carne de res', 'g', 0.026, 2500, 250, 2, 2, 0.5, p1, true),
    (rest, 'Carne molida', 'g', 0.018, 500, 250, 2, 2, 0.5, p1, true),
    (rest, 'Mondongo', 'g', 0.013, 1250, 250, 2, 2, 0.5, p1, true),
    (rest, 'Arroz', 'g', 0.00385, 50000, 1000, null, 6, 1.65, p3, true),
    (rest, 'Fideo', 'g', 0.004, 5000, 1000, null, 6, 1.65, p3, true),
    (rest, 'Papa', 'g', 0.0047, 64750, 250, null, 6, 1.65, p2, true),
    (rest, 'Cebolla', 'g', 0.005, 12750, 250, null, 6, 1.65, p2, true),
    (rest, 'Tomate', 'g', 0.006, 9000, 250, null, 6, 1.65, p2, true),
    (rest, 'Ají', 'g', 0.007, 2750, 250, null, 6, 1.65, p2, true),
    (rest, 'Huevo', 'g', 0.008, 5500, 250, null, 6, 1.65, p3, true),
    (rest, 'Verdura china', 'g', 0.008, 500, 250, null, 6, 1.65, p2, true),
    (rest, 'Ulluco', 'g', 0.006, 1250, 250, null, 6, 1.65, p2, true),
    (rest, 'Aceite', 'ml', 0.006, 6000, 1000, null, 6, 1.65, p3, true),
    (rest, 'Choclo', 'unid', 3, 13, 1, null, 6, 1.65, p2, true);

  -- 5) Platos: las entradas van incluidas en el menú (precio 0); el segundo cuesta el precio del menú.
  insert into public.platos (restaurante_id, nombre, categoria, precio) values
    (rest, 'Papa a la huancaína', 'Entrada', 0),
    (rest, 'Ocopa', 'Entrada', 0),
    (rest, 'Huevo a la rusa', 'Entrada', 0),
    (rest, 'Ensalada rusa', 'Entrada', 0),
    (rest, 'Tequeños', 'Entrada', 0),
    (rest, 'Papa con crema de pimiento', 'Entrada', 0),
    (rest, 'Salpicón de pollo', 'Entrada', 0),
    (rest, 'Ensalada fresca', 'Entrada', 0),
    (rest, 'Ensalada cocida', 'Entrada', 0),
    (rest, 'Ensalada blanca', 'Entrada', 0),
    (rest, 'Pollo a la olla', 'Segundo', 14),
    (rest, 'Pollada', 'Segundo', 14),
    (rest, 'Arroz con pollo', 'Segundo', 14),
    (rest, 'Lomo saltado', 'Segundo', 14),
    (rest, 'Escabeche de pollo', 'Segundo', 14),
    (rest, 'Tallarín rojo', 'Segundo', 14),
    (rest, 'Tallarín verde con pollo', 'Segundo', 14),
    (rest, 'Pollo salteado', 'Segundo', 14),
    (rest, 'Pollo oriental', 'Segundo', 14),
    (rest, 'Pachamanca', 'Segundo', 14),
    (rest, 'Estofado de pollo', 'Segundo', 14),
    (rest, 'Pollo al vino', 'Segundo', 14),
    (rest, 'Mondonguito', 'Segundo', 14),
    (rest, 'Cau cau', 'Segundo', 14),
    (rest, 'Olluquito', 'Segundo', 14);

  -- 6) Recetas (cuánto lleva UN plato; las cantidades vienen de datos/caso.py).
  insert into public.recetas (plato_id, insumo_id, cantidad)
  select p.id, i.id, x.c
  from (values
    ('Papa a la huancaína','Papa',200),('Papa a la huancaína','Ají',20),('Papa a la huancaína','Huevo',30),
    ('Ocopa','Papa',200),('Ocopa','Ají',10),('Ocopa','Huevo',30),
    ('Huevo a la rusa','Huevo',60),('Huevo a la rusa','Papa',100),
    ('Ensalada rusa','Papa',120),('Ensalada rusa','Huevo',30),
    ('Tequeños','Aceite',30),
    ('Papa con crema de pimiento','Papa',200),('Papa con crema de pimiento','Aceite',10),
    ('Salpicón de pollo','Pollo',100),('Salpicón de pollo','Papa',80),('Salpicón de pollo','Tomate',40),('Salpicón de pollo','Cebolla',30),
    ('Ensalada fresca','Tomate',80),('Ensalada fresca','Cebolla',40),
    ('Ensalada cocida','Papa',100),('Ensalada cocida','Choclo',0.25),
    ('Ensalada blanca','Papa',100),('Ensalada blanca','Cebolla',20),
    ('Pollo a la olla','Pollo',250),('Pollo a la olla','Papa',180),('Pollo a la olla','Cebolla',30),('Pollo a la olla','Huevo',20),('Pollo a la olla','Arroz',200),
    ('Pollada','Pollo',300),('Pollada','Papa',200),('Pollada','Ají',15),('Pollada','Aceite',30),('Pollada','Arroz',200),
    ('Arroz con pollo','Pollo',250),('Arroz con pollo','Cebolla',30),('Arroz con pollo','Ají',15),('Arroz con pollo','Aceite',15),('Arroz con pollo','Arroz',200),
    ('Lomo saltado','Carne de res',180),('Lomo saltado','Cebolla',80),('Lomo saltado','Tomate',80),('Lomo saltado','Papa',200),('Lomo saltado','Aceite',30),('Lomo saltado','Arroz',200),
    ('Escabeche de pollo','Pollo',250),('Escabeche de pollo','Cebolla',120),('Escabeche de pollo','Ají',15),('Escabeche de pollo','Aceite',20),('Escabeche de pollo','Huevo',30),('Escabeche de pollo','Arroz',200),
    ('Tallarín rojo','Fideo',180),('Tallarín rojo','Carne molida',120),('Tallarín rojo','Tomate',150),('Tallarín rojo','Cebolla',50),('Tallarín rojo','Aceite',15),
    ('Tallarín verde con pollo','Fideo',180),('Tallarín verde con pollo','Pollo',250),('Tallarín verde con pollo','Cebolla',30),('Tallarín verde con pollo','Aceite',15),
    ('Pollo salteado','Pollo',200),('Pollo salteado','Cebolla',80),('Pollo salteado','Tomate',80),('Pollo salteado','Papa',150),('Pollo salteado','Aceite',20),('Pollo salteado','Arroz',200),
    ('Pollo oriental','Pollo',200),('Pollo oriental','Verdura china',80),('Pollo oriental','Cebolla',50),('Pollo oriental','Aceite',20),('Pollo oriental','Arroz',200),
    ('Pachamanca','Pollo',150),('Pachamanca','Carne de res',100),('Pachamanca','Papa',200),('Pachamanca','Choclo',0.5),('Pachamanca','Arroz',200),
    ('Estofado de pollo','Pollo',250),('Estofado de pollo','Papa',150),('Estofado de pollo','Tomate',80),('Estofado de pollo','Cebolla',50),('Estofado de pollo','Aceite',15),('Estofado de pollo','Arroz',200),
    ('Pollo al vino','Pollo',250),('Pollo al vino','Papa',100),('Pollo al vino','Cebolla',60),('Pollo al vino','Aceite',15),('Pollo al vino','Arroz',200),
    ('Mondonguito','Mondongo',200),('Mondonguito','Papa',150),('Mondonguito','Ají',15),('Mondonguito','Cebolla',40),('Mondonguito','Aceite',15),('Mondonguito','Arroz',200),
    ('Cau cau','Mondongo',180),('Cau cau','Papa',200),('Cau cau','Ají',20),('Cau cau','Cebolla',40),('Cau cau','Aceite',15),('Cau cau','Arroz',200),
    ('Olluquito','Carne de res',100),('Olluquito','Ulluco',250),('Olluquito','Cebolla',30),('Olluquito','Ají',10),('Olluquito','Aceite',10),('Olluquito','Arroz',200)
  ) x(plato, insumo, c)
  join public.platos p on p.nombre = x.plato and p.restaurante_id = rest
  join public.insumos i on i.nombre = x.insumo and i.restaurante_id = rest;

  -- 7) Fechas: S múltiplo de 7 (conserva el día de la semana) y, si pasa de hoy, se retroceden 182 días.
  s := 7 * ceil((hoy - date '2026-10-31')::numeric / 7)::int;

  drop table if exists pg_temp._ventas_csv;
  drop table if exists pg_temp._plan_csv;
  create temp table _ventas_csv (fecha date not null, tipo text not null, plato text not null, cantidad int not null)
    on commit drop;
  create temp table _plan_csv (fecha date not null, plato text not null) on commit drop;

  insert into _ventas_csv (fecha, tipo, plato, cantidad)
  select case when x.f + s > hoy then x.f + s - 182 else x.f + s end, x.tipo, x.plato, x.cantidad
  from (
    select split_part(l, '|', 1)::date as f, split_part(l, '|', 2) as tipo,
           split_part(l, '|', 3) as plato, split_part(l, '|', 4)::int as cantidad
    from string_to_table(v_ventas, E'\n') l where l <> ''
  ) x;

  insert into _plan_csv (fecha, plato)
  select case when x.f + s > hoy then x.f + s - 182 else x.f + s end, y.plato
  from (
    select split_part(l, '|', 1)::date as f, split_part(l, '|', 2) as segundos, split_part(l, '|', 3) as entradas
    from string_to_table(v_plan, E'\n') l where l <> ''
  ) x
  cross join lateral unnest(string_to_array(x.segundos, ';') || string_to_array(x.entradas, ';')) as y(plato);

  -- 8) Ventas: UNA por día operativo (cierre del día a las 21:00 de Lima). total = suma de sus renglones.
  insert into public.ventas (restaurante_id, fecha, total, tipo, metodo_pago)
  select rest, (c.fecha + time '21:00') at time zone 'America/Lima', sum(c.cantidad * p.precio), 'mesa', 'efectivo'
  from _ventas_csv c
  join public.platos p on p.nombre = c.plato and p.restaurante_id = rest
  group by c.fecha
  order by c.fecha;

  -- Un renglón por plato del CSV; el trigger descuenta el stock por receta (el stock queda negativo
  -- hasta las compras y el ajuste de abajo; no hay restricción de stock mínimo).
  insert into public.venta_detalle (venta_id, plato_id, cantidad, precio_unitario)
  select v.id, p.id, c.cantidad, p.precio
  from _ventas_csv c
  join public.platos p on p.nombre = c.plato and p.restaurante_id = rest
  join public.ventas v on v.restaurante_id = rest and (v.fecha at time zone 'America/Lima')::date = c.fecha;
  get diagnostics n_detalle = row_count;
  select count(*) into n_esperado from _ventas_csv;
  if n_detalle <> n_esperado then
    raise exception 'Se esperaban % renglones de venta y se cargaron % (¿plato o fecha sin correspondencia?)', n_esperado, n_detalle;
  end if;

  -- El trigger registra los movimientos de venta con la fecha de la carga; se igualan a la de la venta
  -- para que el libro de movimientos cuente la misma historia que las ventas.
  update public.movimientos_inventario m set fecha = v.fecha
    from public.ventas v
   where m.venta_id = v.id and m.tipo = 'venta' and m.restaurante_id = rest;

  -- 9) Menú planificado: el del CSV (con las mismas fechas movidas) y el de los próximos 14 días.
  insert into public.menu_planificado (restaurante_id, fecha, plato_id)
  select rest, c.fecha, p.id
  from _plan_csv c
  join public.platos p on p.nombre = c.plato and p.restaurante_id = rest;
  get diagnostics n_plan = row_count;
  select count(*) into n_esperado from _plan_csv;
  if n_plan <> n_esperado then
    raise exception 'Se esperaban % filas de menú planificado y se cargaron %', n_esperado, n_plan;
  end if;

  -- Cada día operativo futuro f copia el plan de f − 182 (existe porque el historial es circular).
  insert into public.menu_planificado (restaurante_id, fecha, plato_id)
  select rest, f.dia, m.plato_id
  from (select hoy + k as dia from generate_series(1, 14) k) f
  join public.menu_planificado m on m.restaurante_id = rest and m.fecha = f.dia - 182
  where extract(isodow from f.dia) <= 6;
  get diagnostics n_plan_futuro = row_count;

  -- 10) Compras de ejemplo (a precio exacto): cubren R días. Las carnes, ayer o anteayer: como duran
  --     2 días, quedan "por vencer" (el trigger calcula vence_el con la vida útil del insumo).
  insert into public.compras (restaurante_id, insumo_id, proveedor_id, cantidad, costo_total, fecha)
  select rest, i.id, i.proveedor_id, x.cantidad, round(x.cantidad * i.costo_unitario, 2),
         ((hoy - x.dias) + time '07:30') at time zone 'America/Lima'
  from (values
    ('Carne molida', 500, 1),
    ('Pollo', 18750, 1),
    ('Carne de res', 2500, 2),
    ('Mondongo', 1250, 2),
    ('Tomate', 9000, 2),
    ('Verdura china', 500, 2),
    ('Ají', 2750, 3),
    ('Cebolla', 12750, 3),
    ('Choclo', 13, 3),
    ('Huevo', 5500, 3),
    ('Papa', 64750, 3),
    ('Aceite', 6000, 4),
    ('Arroz', 50000, 4),
    ('Fideo', 5000, 4),
    ('Ulluco', 1250, 5)
  ) x(insumo, cantidad, dias)
  join public.insumos i on i.nombre = x.insumo and i.restaurante_id = rest;

  -- 11) Mermas y uso propio de ejemplo
  insert into public.movimientos_inventario (restaurante_id, insumo_id, tipo, cantidad, motivo, fecha)
  select rest, i.id, x.tipo, x.c, x.motivo, ((hoy - x.dias) + time '16:00') at time zone 'America/Lima'
  from (values
    ('Tomate', 'merma', -1200, 'Se malogró', 2),
    ('Pollo', 'consumo_propio', -1500, 'Almuerzo del personal', 3),
    ('Verdura china', 'merma', -400, 'Se marchitó', 1)
  ) x(insumo, tipo, c, motivo, dias)
  join public.insumos i on i.nombre = x.insumo and i.restaurante_id = rest;

  -- 12) Conteo: deja el stock actual como se quiere mostrar (4 insumos bajo su punto de reorden y el
  --     resto por encima). Es un movimiento 'ajuste', así el libro de movimientos sigue cuadrando.
  insert into public.movimientos_inventario (restaurante_id, insumo_id, tipo, cantidad, motivo)
  select rest, i.id, 'ajuste', x.stock - i.stock, 'Conteo inicial de la demo'
  from (values
    ('Pollo', 30000),
    ('Carne de res', 3750),
    ('Carne molida', 750),
    ('Mondongo', 2000),
    ('Arroz', 22000),
    ('Fideo', 8000),
    ('Papa', 110000),
    ('Cebolla', 17750),
    ('Tomate', 6250),
    ('Ají', 4500),
    ('Huevo', 8250),
    ('Verdura china', 250),
    ('Ulluco', 2250),
    ('Aceite', 5000),
    ('Choclo', 20)
  ) x(insumo, stock)
  join public.insumos i on i.nombre = x.insumo and i.restaurante_id = rest
  where x.stock <> i.stock;

  -- 13) Las compras fijaron el costo de cada insumo con el último precio pagado: se devuelve al precio
  --     base de datos/caso.py (aquí la diferencia es solo el redondeo a centavos).
  update public.insumos i set costo_unitario = x.p
  from (values
    ('Pollo', 0.007),
    ('Carne de res', 0.026),
    ('Carne molida', 0.018),
    ('Mondongo', 0.013),
    ('Arroz', 0.00385),
    ('Fideo', 0.004),
    ('Papa', 0.0047),
    ('Cebolla', 0.005),
    ('Tomate', 0.006),
    ('Ají', 0.007),
    ('Huevo', 0.008),
    ('Verdura china', 0.008),
    ('Ulluco', 0.006),
    ('Aceite', 0.006),
    ('Choclo', 3)
  ) x(insumo, p)
  where i.nombre = x.insumo and i.restaurante_id = rest;

  -- 14) Gastos fijos y su reparto del mes actual y los dos anteriores
  insert into public.gastos_fijos (restaurante_id, nombre, categoria, monto, dia_mes) values
    (rest, 'Luz', 'servicios', 180, 5),
    (rest, 'Agua', 'servicios', 90, 8),
    (rest, 'Internet', 'servicios', 80, 10),
    (rest, 'Gas', 'servicios', 120, 15),
    (rest, 'Cocinera', 'sueldos', 1300, 30),
    (rest, 'Mozo', 'sueldos', 1100, 30),
    (rest, 'Alquiler del local', 'alquiler', 1200, 1);
  perform public.generar_gastos_mes(rest, hoy);
  perform public.generar_gastos_mes(rest, (hoy - interval '1 month')::date);
  perform public.generar_gastos_mes(rest, (hoy - interval '2 months')::date);

  insert into public.notas_negocio (restaurante_id, texto, vigente_desde, vigente_hasta, origen)
  values (rest, 'El sábado hay un cumpleaños de 40 personas', hoy, hoy + 6, 'manual');

  -- 15) Resumen
  select count(*) into n_ventas from public.ventas where restaurante_id = rest;
  select count(*) into n_movs from public.movimientos_inventario where restaurante_id = rest;
  select count(*) into n_compras from public.compras where restaurante_id = rest;
  v_resumen := jsonb_build_object(
    'hoy', hoy,
    'dias_desplazados_s', s,
    'platos', (select count(*) from public.platos where restaurante_id = rest),
    'insumos', (select count(*) from public.insumos where restaurante_id = rest),
    'recetas', (select count(*) from public.recetas r join public.platos p on p.id = r.plato_id where p.restaurante_id = rest),
    'ventas', n_ventas,
    'primera_venta', (select min((fecha at time zone 'America/Lima')::date) from public.ventas where restaurante_id = rest),
    'ultima_venta', (select max((fecha at time zone 'America/Lima')::date) from public.ventas where restaurante_id = rest),
    'venta_detalle', n_detalle,
    'total_vendido', (select sum(total) from public.ventas where restaurante_id = rest),
    'menu_planificado_historial', n_plan,
    'menu_planificado_proximos_14_dias', n_plan_futuro,
    'compras', n_compras,
    'movimientos_inventario', n_movs,
    'insumos_bajo_punto_de_reorden', (select count(*) from public.insumos_por_agotarse where restaurante_id = rest),
    'insumos_por_vencer', (select count(*) from public.insumos_por_vencer where restaurante_id = rest),
    'gastos', (select count(*) from public.gastos where restaurante_id = rest));
  raise notice 'Seed demo: %', v_resumen;
  perform set_config('demo.resumen_seed', v_resumen::text, false);
end $$;

-- Resumen de lo que cargó (también sale como NOTICE).
select jsonb_pretty(current_setting('demo.resumen_seed', true)::jsonb) as resumen;

-- ---------------------------------------------------------------------
-- Para vincular una cuenta a la demo:
--  * Si el correo empieza con "demo", no hay que hacer nada: al crear el usuario en
--    Supabase → Authentication → Users → Add user (con "Auto confirm"), la migración 0003
--    lo pone solo en el "Restaurante Demo".
--  * Si el correo es otro, la 0003 ya le creó un perfil con un restaurante propio y vacío.
--    Para pasarlo a la demo se actualiza ese perfil (un insert fallaría: el perfil ya existe):
--
--   update public.perfiles p
--      set restaurante_id = r.id
--     from auth.users u, public.restaurantes r
--    where p.user_id = u.id and u.email = 'CORREO_DE_LA_CUENTA_DEMO' and r.nombre = 'Restaurante Demo';
-- ---------------------------------------------------------------------
