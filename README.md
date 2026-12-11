# Memories

Galería de fotos y videos para Android **100% offline**, ultraligera y minimalista, diseñada con estética monocromática AMOLED (`#000000`) y optimizada para fluidez a 60 FPS en dispositivos de gama de entrada (Android 8.0 / API 26+, referencia Motorola Moto G14).

## Características

- **Galería instantánea:** paginación incremental a `MediaStore` agrupada por fechas (*Hoy*, *Ayer*, fecha) con cabeceras pegajosas y caché de miniaturas acotada a 100 MB.
- **Álbumes y Favoritos:** carpetas locales ordenadas por contenido y favoritos persistidos localmente con Drift (SQLite).
- **Visor completo:** zoom por pellizco y doble toque, gestos verticales para cerrar, hoja de metadatos EXIF y reproductor de video nativo (Media3 / ExoPlayer).
- **Editor fotográfico híbrido:** vista previa en GPU a 60 FPS mediante GLSL Fragment Shaders (`shaders/adjustments.frag`) y procesamiento/exportación nativa en Rust (`image`, `flutter_rust_bridge` v2 + `cargokit`) con recorte, rotación, preservación EXIF y diálogo *Sobrescribir original* / *Guardar como copia nueva*.
- **Papelera (30 días):** respaldo temporal con restauración en un toque y purga automática tras 30 días al iniciar la app.
- **Personalización y actualizaciones:** tema oscuro/claro/sistema, selector de columnas (`3`, `4`, `5`), limpieza de caché y actualizador directo desde GitHub Releases (solo consulta internet cuando pulsas *Ajustes → Actualizar*).

## Stack Técnico

- **UI y Navegación:** Flutter (Impeller) + Riverpod
- **Acceso a Media Local:** `photo_manager`
- **Vista Previa del Editor:** GLSL Fragment Shaders en GPU
- **Motor de Procesamiento:** Rust (`flutter_rust_bridge` v2 + `cargokit` + `image`)
- **Video:** `video_player` (Media3 / ExoPlayer)
- **Persistencia Local:** `drift` (SQLite) + `shared_preferences`

## Arquitectura (Feature-First)

```text
memories/
├── android/          # Configuración Gradle, R8/ProGuard, FileProvider, ExifInterface y NDK
├── rust/             # Crate Rust (motor de edición: nitidez, recorte, rotación y codificación)
├── shaders/          # Shaders GLSL (adjustments.frag: nitidez, exposición, brillo, contraste)
└── lib/
    ├── core/         # Tema monocromático, Drift DB, constantes y widgets reutilizables
    └── features/     # onboarding, home, gallery, albums, favorites, viewer, editor, trash, settings
```

## Compilación

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
cd rust && cargo test && cd ..
flutter build apk --release --split-per-abi
```

## Descargas

Las versiones compiladas (APK) están disponibles en [GitHub Releases](https://github.com/gab8mar/memories/releases/latest).
Para Motorola Moto G14 y la mayoría de dispositivos Android recientes (64 bits), descarga `memories-v1.0.0-arm64-v8a.apk` (o actualiza directamente desde **Ajustes → Actualizar** dentro de la app).

> **Nota de privacidad:** Memories abre y funciona 100% sin conexión a internet. La red únicamente se consulta de forma explícita cuando pulsas **Ajustes → Actualizar**.

## Licencia

[MIT](LICENSE) — Copyright (c) 2026 gab8mar
