# Guía de Despliegue y Actualización a Producción — MisRegistros (Ñangareko)

**Versión del documento:** 1.0  
**Estado:** Procedimiento vigente para MVP V1 (Supabase + Render + Netlify + Android APK)

---

## 1. Arquitectura de entornos en producción

| Componente | Servicio / Distribución | Origen del despliegue |
|---|---|---|
| Base de datos y Auth | **Supabase** (`peyeuwzlvvitgahkbjig`) | Migraciones en `supabase/migrations/` |
| Backend API (NestJS) | **Render** (`nangareko-api.onrender.com`) | Automático desde la rama `main` de GitHub |
| Aplicación Web / PWA (iOS y escritorio) | **Netlify** (`*.netlify.app`) | Build local `build/web` subido a Netlify Deploys |
| Aplicación Android | **APK Release** (`app-release.apk`) | Build local compartido con testers |

> **Seguridad:** Ningún archivo de entorno real (`.env`, `.env.json`, `.env.prod.json`) ni claves privadas deben subirse al repositorio. Todos están ignorados en `.gitignore`.

---

## 2. Flujo de ramas recomendado

- **`main`**: código en producción. Render observa esta rama. Nunca desarrollar directamente aquí.
- **`develop`**: rama de integración donde se agrupan cambios probados antes de liberar.
- **`feature/<nombre>`** o **`fix/<nombre>`**: una rama temporal por cada mejora o corrección (por ejemplo, `feature/scan-receipt` o `fix/profile-version`).

---

## 3. Ciclo paso a paso para subir cambios a producción

### Paso 1 — Crear una rama desde `develop`
```bash
git checkout develop
git pull origin develop
git checkout -b feature/<nombre-del-cambio>
```

### Paso 2 — Desarrollar y probar en local
- **Backend local** (usa `backend/.env`):
  ```bash
  npm --prefix backend run start:dev
  ```
- **Flutter local** (usa `mobile/mis_registros/.env.json` apuntando a `http://localhost:3000`):
  - En Android físico por USB, habilitar el túnel antes de abrir la app:
    ```bash
    ~/Library/Android/sdk/platform-tools/adb reverse tcp:3000 tcp:3000
    ```
  - Correr desde VS Code o terminal con `--dart-define-from-file=.env.json`.

### Paso 3 — Validar antes de commitear
Ejecutar según lo modificado:

- **Backend:**
  ```bash
  npm --prefix backend run build && npm --prefix backend test
  ```
- **Flutter:**
  ```bash
  cd mobile/mis_registros && flutter analyze && flutter test
  ```

### Paso 4 — Base de datos (solo si agregaste migraciones SQL)
1. Crear siempre una **nueva migración** en `supabase/migrations/` (nunca editar migraciones ya aplicadas).
2. Diseñar los cambios para que sean **compatibles hacia atrás** (agregar columnas o funciones nuevas antes de retirar las anteriores, para no romper APKs viejos).
3. Aplicar la migración en Supabase **antes** de subir el código que depende de ella:
   ```bash
   npx supabase db push --remote
   ```

### Paso 5 — Commitear, integrar a `develop` y liberar a `main`
```bash
git status
git add -A
git commit -m "feat(...): descripción clara del cambio"

git checkout develop
git merge --no-ff feature/<nombre-del-cambio> -m "merge: <resumen>"

git checkout main
git merge --no-ff develop -m "release: Ñangareko vX.Y.Z"
git tag -a vX.Y.Z -m "Ñangareko vX.Y.Z"

git push origin develop main vX.Y.Z
git checkout develop
```

**Convención de tags:**
- `v0.2.1` (patch): correcciones pequeñas o mejoras de texto/UI.
- `v0.3.0` (minor): nuevas funcionalidades.

---

## 4. Cómo actualizar cada componente en producción

### 4.1. Backend (Render) — Automático
- Al hacer `git push origin main`, **Render** detecta el nuevo commit y despliega automáticamente usando:
  - **Root Directory:** `backend`
  - **Build Command:** `npm install --include=dev && npm run build`
  - **Start Command:** `npm run start:prod`
- Variables requeridas en Render (`Environment`):
  - `NODE_ENV=production`
  - `SUPABASE_URL=https://<tu-proyecto>.supabase.co`
  - `SUPABASE_ANON_KEY=<tu-clave-anon-o-publishable>` *(nunca `service_role`)*
  - `CORS_ORIGIN=https://<tu-sitio>.netlify.app` *(sin barra `/` al final)*
- Verificar en Render que el deploy pase a estado **Live**.

### 4.2. Aplicación Web / PWA (Netlify)
1. Verificar que `mobile/mis_registros/.env.prod.json` (local, gitignored) apunte a la URL de producción:
   ```json
   {
     "SUPABASE_URL": "https://<tu-proyecto>.supabase.co",
     "SUPABASE_ANON_KEY": "<tu-clave-anon-o-publishable>",
     "API_BASE_URL": "https://nangareko-api.onrender.com"
   }
   ```
2. Compilar la versión de producción:
   ```bash
   cd mobile/mis_registros
   flutter build web --release --dart-define-from-file=.env.prod.json
   ```
3. Entrar a **Netlify → tu sitio existente → Deploys** y arrastrar la carpeta `mobile/mis_registros/build/web` en el área de subida manual.
   - Esto actualiza tu **misma URL** sin cambiar el enlace de tus usuarios.

### 4.3. Aplicación Android (APK Release)
1. **Incrementar la versión** en `mobile/mis_registros/pubspec.yaml`:
   - Ejemplo: cambiar `version: 1.0.0+1` a `version: 1.0.1+2`.
   - El número después del `+` (`versionCode`) **debe aumentar siempre** para que Android permita actualizar sobre la app instalada sin perder sesión ni datos.
2. Compilar el APK release:
   ```bash
   cd mobile/mis_registros
   flutter build apk --release --dart-define-from-file=.env.prod.json
   ```
3. El archivo queda en:
   ```text
   mobile/mis_registros/build/app/outputs/flutter-apk/app-release.apk
   ```
4. Compartirlo con los testers. Al abrirlo, Android ofrecerá **Actualizar** la aplicación existente.

---

## 5. Checklist rápido antes de cada release

- [ ] No hay archivos `.env`, `.env.json` ni claves en `git status`.
- [ ] `npm --prefix backend run build && npm --prefix backend test` en verde.
- [ ] `flutter analyze && flutter test` en verde.
- [ ] Si hubo cambios SQL, `npx supabase db push --remote` ejecutado primero.
- [ ] Si se genera un APK nuevo, `version` en `pubspec.yaml` incrementada (`+N`).
- [ ] Render en estado **Live** tras el push a `main`.
- [ ] Smoke test rápido en producción (iniciar sesión, ver Resumen, Cuentas y Movimientos).

---

## 6. Qué hacer si algo falla en producción (Rollback)

- **Backend (Render):** En **Render → Events**, elegir el deploy anterior que funcionaba y tocar **Rollback to this deploy**.
- **Web (Netlify):** En **Netlify → Deploys**, elegir el deploy anterior y tocar **Publish deploy** (instantáneo).
- **Git:** Nunca usar `git reset --hard` sobre `main` ya publicado; crear un commit de reversión (`git revert <hash>`) y pushear a `main`.
