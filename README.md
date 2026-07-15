# PagoNexo — Proyecto transversal de la ruta PostgreSQL

Motor de datos para una plataforma ficticia de pagos y conciliación multi-tenant. Ver [`docs/business-context.md`](docs/business-context.md) para el problema de negocio completo.

## Cómo levantar la base de datos

```bash
cp .env.example .env
# edita .env si quieres otras credenciales

docker compose up -d

# conectarte con psql dentro del contenedor
docker exec -it pagonexo_db psql -U pagonexo_admin -d pagonexo_db

# ver logs
docker compose logs -f postgres

# apagar (los datos persisten en el volumen)
docker compose down

# apagar y borrar todos los datos (para empezar de cero)
docker compose down -v
```

Cualquier archivo `.sql` que pongas en `db/init/` se ejecuta automáticamente **solo la primera vez** que se crea el volumen. Si ya existe el volumen y quieres que corra de nuevo, usa `docker compose down -v` primero.

## Estructura del repositorio

```text
pagonexo/
├── README.md
├── docker-compose.yml
├── .env.example
├── .gitignore
├── db/
│   ├── init/                 # scripts que corren solo al crear el contenedor
│   │   └── 001_extensions.sql
│   ├── migrations/           # cambios versionados y numerados (Fase 1 en adelante)
│   │   ├── 0001_create_tenants.sql
│   │   ├── 0002_create_merchants.sql
│   │   └── ...
│   └── seeds/                # datos de prueba (generate_series, etc. — Fase 2)
│       └── generate_test_data.sql
├── docs/
│   ├── business-context.md              # problema de negocio (este documento)
│   ├── postgresql-initial-assessment.md # Fase 0
│   ├── architecture.md
│   ├── data-model.md
│   ├── transaction-boundaries.md        # Fase 3
│   ├── isolation-decisions.md           # Fase 3
│   ├── indexing-report.md               # Fase 2
│   ├── performance-tests.md             # Fase 2 / 6
│   ├── backup-restore.md                # Fase 8
│   ├── security-model.md                # Fase 7
│   ├── adr/                             # decisiones de arquitectura (Fase 9)
│   │   └── 0001-numeric-para-dinero.md
│   └── runbooks/
│       └── postgresql-slow-database.md  # Fase 5
├── tests/
│   └── concurrency/                     # Fase 3: laboratorios de concurrencia
│       ├── lost_update.sql
│       └── deadlock.sql
├── scripts/
│   ├── backup.sh
│   └── restore.sh
└── .github/
    └── workflows/
        └── ci.yml   # opcional: levanta Postgres en CI y corre pruebas de esquema
```

## Cómo organizar el trabajo en Git/GitHub

- **Un commit por fase mínimo, idealmente varios.** No hagas un solo commit gigante al final de cada fase; documenta el progreso real.
- **Ramas por fase**: `feature/fase-1-modelado`, `feature/fase-2-indices`, etc. Al terminar cada fase, mergea a `main` y crea un tag: `git tag fase-2-completa`.
- **Los ADR van directo a `docs/adr/`** conforme los tomas, no al final — son más útiles como registro histórico que como resumen retroactivo.
- **`db/migrations/` es tu fuente de verdad del esquema**, no capturas de pantalla de `psql`. Cada archivo debe poder aplicarse de forma reproducible sobre una base vacía.
- **Usa un GitHub Project (kanban)** con las columnas de la tabla "Evaluación final" de la ruta (Modelado, Constraints, SQL, Índices, Planner, Concurrencia, Idempotencia, Operación, Vacuum, Seguridad, Recuperación, Arquitectura) para ver tu avance real fase a fase.
- **Nunca subas `.env`** (ya está en `.gitignore`) ni dumps de la base (`*.dump`) al repo.
