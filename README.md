# Dengue360

Sistema configurable de prevención comunitaria, control larvario y gestión territorial del dengue. Aplicación Android para ciudadanos y trabajadores, portal web para administración y API compartida con PostgreSQL.

Actualmente: Fase 1 (cimientos y configuración) cerrada y aprobada. La matriz de alcance, pruebas y evidencias de aceptación se registra en `docs/fases/fase-01.md`. La Fase 2 (territorio, mapas y padrón) aún no se ha iniciado. El documento de alcance y el prompt maestro se conservan en la raíz; `AGENTS.md` especifica el procedimiento de trabajo de cada fase.

## Estructura

- `backend/`: FastAPI, SQLAlchemy, Alembic, seguridad, API, migraciones y pruebas.
- `frontend/`: Flutter/Dart; aplicación Android y portal web adaptable, con componentes compartidos.
- `docs/fases/`: actas de revisión técnica y criterios de cierre.

## Puesta en marcha local (Windows)

Se necesita Python, PostgreSQL, Flutter, Android Studio/SDK y un emulador o dispositivo Android para desarrollo. La base local utilizada es `sistema_dengue`; en un ambiente nuevo debe existir una base vacía y un usuario con permisos sobre ella.

Desde la raíz del proyecto, en PowerShell:

```powershell
python -m venv .venv
.venv\Scripts\python.exe -m pip install -r backend\requirements-dev.in
Copy-Item backend\.env.example backend\.env
```

Si `.venv` y `.env` ya existen, no volver a crearlos ni sobrescribirlos. Configurar `DATABASE_URL`, `BOOTSTRAP_ADMIN_EMAIL` y una contraseña inicial privada de al menos 10 caracteres en `backend/.env`. `CORS_ORIGINS` debe contener los orígenes exactos del portal. El archivo `.env` está excluido de Git.

```powershell
cd backend
..\.venv\Scripts\python.exe -m alembic upgrade head
..\.venv\Scripts\python.exe -m app.bootstrap
..\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

La migración instala el esquema. El bootstrap crea la configuración inicial, catálogos y administrador si no existen; no vuelve a establecer credenciales. Los usuarios deben cambiar las contraseñas temporales la primera vez que ingresen. La cuenta inicial se identifica en `BOOTSTRAP_ADMIN_EMAIL`; consultar su contraseña temporal en `BOOTSTRAP_ADMIN_PASSWORD` sin compartir ni versionar el archivo.

- Estado del backend: `http://127.0.0.1:8000/health`.
- API OpenAPI/Swagger: `http://127.0.0.1:8000/docs`.
- API versionada: `/api/v1`.

En otra terminal, desde la raíz:

```powershell
cd frontend
flutter pub get
flutter devices
flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

Para el portal web, en otra terminal:

```powershell
cd frontend
flutter run -d chrome --web-port=8080 --dart-define=API_BASE_URL=http://localhost:8000/api/v1
```

Abrir el portal usando `http://localhost:8080` si se configuró la API con `localhost`. Ambos consumen la misma API y base de datos. El portal permite exclusivamente acceso administrativo; los tres roles pueden acceder desde la app Android. El registro público crea siempre cuentas ciudadanas.

## Verificación

```powershell
cd backend
..\.venv\Scripts\python.exe -m pytest -q
..\.venv\Scripts\ruff.exe check app tests
..\.venv\Scripts\python.exe -m alembic check
```

Las pruebas del backend crean y eliminan exclusivamente un esquema de pruebas separado; no limpian las tablas del ambiente local. Se puede declarar `TEST_DATABASE_URL` para utilizar una BD de pruebas dedicada.

```powershell
cd frontend
flutter analyze
flutter test
flutter build web --release --dart-define=API_BASE_URL=http://localhost:8000/api/v1
flutter build apk --debug --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

Los builds anteriores son para pruebas locales. La distribución Android firmada y la configuración HTTPS de despliegue corresponden a una fase posterior. En producción se exige HTTPS, cookies seguras, orígenes explícitos y una URL de API HTTPS de release. No usar las credenciales o la configuración local en un despliegue público.

## Seguridad y privacidad

Contraseñas Argon2, tokens aleatorios almacenados como hashes con caducidad y revocación, cookies HttpOnly para web con protección CSRF y almacenamiento seguro en Android. La API controla los permisos; no se confía en la visibilidad de menús para autorizar una operación. Los datos de dengue individuales serán accesibles únicamente a personal autorizado en fases posteriores. Trabajar con datos ficticios durante toda la evaluación.
