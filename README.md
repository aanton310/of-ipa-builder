# OFClient (iOS IPA Builder)

Cliente nativo en pantalla completa para **OnlyFans** optimizado para **iPhone 15 Pro Max** e **iOS 27**, compilado automáticamente como `.ipa` sin firmar mediante GitHub Actions.

## Mejoras incluidas (v1.1.0)
- **Pantalla completa real (edge-to-edge)**: ocupa el 100% de la pantalla respetando Dynamic Island y barra de inicio, con opción de **Modo inmersivo** para ocultar la barra de estado.
- **Sincronización automática de tema**: detecta el modo claro/oscuro activo en OnlyFans y adapta el fondo y la barra de estado automáticamente.
- **Bloqueo biométrico (Face ID / Touch ID)** y **Escudo de privacidad** que difumina la app en la vista multitarea.
- **Menú rápido flotante y arrastrable (`•••`)**:
  - Navegación rápida: Atrás, Adelante, Recargar, Subir arriba, Inicio.
  - Accesos directos: Feed, Mensajes, Notificaciones, Colecciones y Ajustes.
  - Compartir enlace, copiar URL, abrir en Safari, limpiar caché sin cerrar sesión o borrar datos por completo.
- **Popups OAuth / verificación 3DS reales**: abre `window.open` en una ventana modal nativa conservando `window.opener` y cerrándose automáticamente al terminar.
- **Descargas y multimedia**: soporte para descarga de archivos con hoja de compartir de iOS, reproducción inline, Picture-in-Picture (PiP) y pantalla completa en video.
- **Barra de progreso y recuperación ante errores**: indicador superior de carga y pantalla de reintento si falla la conexión.

## Descargar el `.ipa`
1. Abre la pestaña **Actions** en GitHub y entra en la última ejecución de **Build Unsigned IPA**.
2. Descarga el artefacto **`OFClient-unsigned-ipa`**.
3. Extrae `OFClient-unsigned.ipa` e instálalo con AltStore, SideStore, Sideloadly o TrollStore.
