# Dengue360 — clientes Flutter

Una base Flutter compartida para aplicación Android y portal web administrativo. La API y las instrucciones de instalación, análisis, pruebas y compilación se encuentran en el [README general](../README.md).

`lib/core/` contiene API, gestión de sesión, tema y componentes; `lib/features/` contiene las pantallas. `test/` contiene pruebas de widgets y API simulada. Los permisos reales se validan siempre en el backend.

El portal carga CanvasKit y las fuentes Roboto desde sus archivos locales. Roboto procede de los recursos de la distribución Flutter y se redistribuye bajo Apache License 2.0; consultar `assets/fonts/roboto_license.txt`.
