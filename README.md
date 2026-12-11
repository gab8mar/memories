# Memories

Galería de fotos y videos para Android **100% offline**, ultraligera y minimalista, diseñada con estética monocromática AMOLED (`#000000`) y optimizada para fluidez a 60 FPS en dispositivos de gama de entrada (Android 8.0 / API 26+, referencia Motorola Moto G14).

## Stack Técnico

- **UI y Navegación:** Flutter (Impeller) + Riverpod
- **Acceso a Media Local:** `photo_manager` (consultas paginadas a `MediaStore`)
- **Vista Previa del Editor:** GLSL Fragment Shaders en GPU
- **Motor de Procesamiento:** Rust (`flutter_rust_bridge` v2 + `cargokit`)
- **Video:** `video_player` (Media3 / ExoPlayer)
- **Persistencia Local:** `drift` (SQLite) + `shared_preferences`

## Arquitectura (Feature-First)

```text
memories/
├── android/          # Configuración Gradle, permisos MediaStore y NDK
├── rust/             # Crate Rust (motor de edición y procesamiento EXIF)
├── shaders/          # Shaders GLSL para vista previa en tiempo real
└── lib/
    ├── core/         # Tema monocromático, router, constantes, utilidades y widgets
    └── features/     # gallery, albums, favorites, viewer, editor, trash, settings
```

## Fases de Desarrollo

- **Fase 0:** Entorno, scaffolding Flutter + Rust bridge y repositorio GitHub (MIT)
- **Fase 1:** Core, tema oscuro AMOLED, permisos Android, base local y opción de actualización
- **Fase 2:** Galería paginada por fechas, álbumes y favoritos
- **Fase 3:** Visor de fotos con zoom/gestos y reproductor de video
- **Fase 4:** Motor de edición híbrido (GLSL + Rust)
- **Fase 5:** Papelera (30 días) y ajustes
- **Fase 6:** Optimización R8/ProGuard y APKs `--split-per-abi`

## Descargas

Las versiones compiladas (APK) están disponibles en [GitHub Releases](https://github.com/gab8mar/memories/releases/latest).
Para Motorola Moto G14 y la mayoría de dispositivos Android recientes (64 bits), descarga `memories-v0.1.0-arm64-v8a.apk` (o el archivo `arm64-v8a` de la última versión).

> **Nota de privacidad:** Memories abre y funciona 100% sin conexión a internet. La red únicamente se consulta de forma explícita cuando pulsas **Ajustes → Actualizar**.

## Licencia

[MIT](LICENSE) — Copyright (c) 2026 gab8mar
