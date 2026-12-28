# Hacer capturas de pantalla en un Kobo y subirlas automáticamente con NickelMenu

**Nota:** Esto solo funciona en Kobos con **firmware 4.x**. NickelMenu no es compatible con el firmware 5.x ni 6.x, así que **si tu Kobo sigue en 4.x, desactiva las actualizaciones automáticas** y no instales la que te ofrezca la pantalla de inicio.

Con estos scripts el botón de encendido del Kobo pasa a hacer capturas de pantalla cuando lo activamos desde el menú, nos avisa en pantalla de cada captura y las sube solas a un servidor. En mi caso lo tengo en un **Kobo Clara Colour con firmware 4.46**, subiendo las capturas a un [copyparty](https://github.com/9001/copyparty) de mi homelab.

- [Requisitos](#requisitos)
- [Instalación](#instalación)
  - [Instalar NickelMenu y NickelDBus](#instalar-nickelmenu-y-nickeldbus)
  - [Copiar los scripts](#copiar-los-scripts)
  - [Editar config.sh](#editar-configsh)
  - [Editar Kobo eReader.conf](#editar-kobo-ereaderconf)
- [Uso](#uso)
- [Actualizar](#actualizar)
- [Problemas](#problemas)
- [Cómo funciona](#cómo-funciona)
- [Desinstalar](#desinstalar)
- [Opcional - El servidor (copyparty y rclone)](#opcional---el-servidor-copyparty-y-rclone)
- [Notas](#notas)
- [Licencia](#licencia)

## Requisitos

- Un Kobo con **firmware 4.x**.
- [NickelMenu](https://github.com/pgaskin/NickelMenu/releases), que añade el menú desde donde lo controlamos todo.
- [NickelDBus](https://github.com/shermp/NickelDBus/releases), para los avisos en pantalla y para activar y desactivar el modo captura.
- Un servidor donde subir las capturas. Los scripts están hechos para **copyparty**, pero esta parte es de libre elección (ver [Opcional - El servidor](#opcional---el-servidor-copyparty-y-rclone)).

No hace falta instalar nada más en el Kobo: para subir las capturas se usa `curl` si existe y, si no, el `nc` que ya trae.

## Instalación

Conectaremos el Kobo por USB, le daremos a **"Conectar"** y en el explorador de archivos **mostraremos los archivos ocultos** (en Windows: Vista → Mostrar → Elementos ocultos).

### Instalar NickelMenu y NickelDBus

1. **Descargaremos el `KoboRoot.tgz`** de la última versión de [NickelMenu](https://github.com/pgaskin/NickelMenu/releases).

2. Lo **copiaremos dentro de la carpeta `.kobo`** del Kobo, expulsaremos el Kobo y esperaremos a que se reinicie.

3. Tras el reinicio nos aparecerá **"NickelMenu" en la barra inferior**.

![NickelMenu en la barra inferior](img/NickelMenu_barra.png)

4. **Haremos lo mismo con el `KoboRoot.tgz` de [NickelDBus](https://github.com/shermp/NickelDBus/releases)**. Es importante instalarlos de uno en uno, nunca los dos a la vez.

### Copiar los scripts

**Copiaremos el contenido de la carpeta `KOBOeReader`** de este repositorio en la raíz del Kobo, combinando carpetas si nos lo pregunta. Nos tiene que quedar así:

```
.adds/nm/subir-capturas
.adds/nm/capturas-modo
.adds/nm/energia
.adds/subir-capturas/comun.sh
.adds/subir-capturas/subir.sh
.adds/subir-capturas/vigilar.sh
.adds/subir-capturas/config.sh
```

### Editar config.sh

**Editaremos `.adds/subir-capturas/config.sh`** con cualquier editor de texto, rellenando las siguientes variables:

- **URL_SERVIDOR** --> Carpeta de copyparty donde se subirán las capturas, terminada en `/`. Solo `http://`, salvo que se use `curl`.
- **PASSWORD_SERVIDOR** --> Contraseña de la cuenta de copyparty que usará el Kobo (`usuario:contraseña` si copyparty usa `--usernames`).
- **PATRON_CAPTURAS** --> Expresión regular de los nombres de las capturas. Por defecto `^screen.*\.png$`.
- **SEGUNDOS_ESPERA_RED** --> Tiempo máximo esperando al wifi y al servidor. Por defecto `45`.
- **MINUTOS_SIN_CAPTURAS_PARA_DESACTIVAR** --> Desactiva solo el modo captura tras esos minutos sin capturas. Con `0` no se desactiva nunca.

También valen los nombres antiguos (`URL`, `PASSWORD`, `PATRON`, `ESPERA_RED` e `INACTIVO_MIN`), así que no hace falta cambiar un `config.sh` que ya tuviéramos.

### Editar Kobo eReader.conf

En `.kobo/Kobo/Kobo eReader.conf`, debajo de `[FeatureSettings]`, **agregaremos la siguiente línea** para que el Kobo no indexe las carpetas ocultas:

```
ExcludeSyncFolders=(\\.(?!kobo|adobe).+|([^.][^/]*/)+\\..+)
```

Si teníamos la línea `Screenshots=true`, **la quitaremos**, ya que el modo captura se controla desde el menú.

Por último **expulsaremos el Kobo y lo reiniciaremos**.

## Uso

Al abrir **NickelMenu** nos aparecerán las nuevas opciones:

![Opciones de NickelMenu](img/NickelMenu_opciones.png)

- **Activar capturas / Desactivar capturas** --> Es una sola opción que cambia de nombre según el estado, así sabemos de un vistazo si el modo captura está activo.
- **Subir capturas** --> Subida manual de las capturas pendientes.
- **Apagar / Reiniciar** --> Apagan o reinician el Kobo sin mantener pulsado el botón (que con el modo captura activo haría una captura).

1. Pulsaremos **"Activar capturas"** y nos aparecerá el aviso de que ya podemos hacer capturas con el botón de encendido.

![Aviso de capturas activadas](img/NickelMenu_activar_notificaciones.png)

2. **Cada pulsación corta del botón de encendido** hará una captura y nos avisará con el número de capturas que hay en el Kobo.

![Aviso de captura guardada](img/NickelMenu_guardar_captura.png)

3. Si el wifi está conectado, **cada captura se sube sola** a los pocos segundos y sin avisos, para que no salgan en la siguiente captura. Si no hay wifi, se queda pendiente.

4. Al pulsar **"Desactivar capturas"**, el botón vuelve a suspender el Kobo, se enciende el wifi y **se suben las capturas pendientes**. Veremos los mismos avisos si pulsamos **"Subir capturas"** en cualquier momento.

![Aviso de subida de capturas](img/NickelMenu_subir_captura.png)

5. Cuando el servidor confirma que las ha recibido, **nos avisa y las borra del Kobo**.

![Aviso de capturas enviadas](img/NickelMenu_captura_subida.png)

Cada captura se guarda en el servidor como `kobo_AAAAMMDD-HHMMSS_<nombre original>.png`, con la fecha y hora en que se hizo (los espacios, tildes y símbolos del nombre se cambian por `_`). Si la subida falla, la captura se queda en el Kobo para el siguiente intento.

## Actualizar

1. **Desactivaremos las capturas** antes de conectar el USB.

2. **Copiaremos todo** salvo `config.sh` (nuestra configuración) y `nm/capturas-modo` (el estado del menú).

3. **Expulsaremos y reiniciaremos** el Kobo.

## Problemas

Todo queda registrado en `.adds/subir-capturas/subir.log`, que podremos ver conectando el Kobo por USB.

- **`vigilar: falta NickelDBus`** --> NickelDBus no está instalado.
- **"No conecta con el servidor"** --> Nadie responde en `URL_SERVIDOR`. Revisar el wifi, la dirección y el puerto.
- **"Contraseña incorrecta (401)"** --> Revisar `PASSWORD_SERVIDOR`.
- **"Sin permiso (403)"** --> La contraseña no es correcta o la cuenta no puede subir a esa carpeta.
- **"La carpeta no existe (404)"** o **"El servidor responde con error..."** --> Revisar `URL_SERVIDOR` y el propio servidor. Un `301` o `302` indica que redirige a otra dirección, por ejemplo a `https://`.
- **"Subida en marcha"** --> Hay otra subida sin terminar y esperamos a que acabe. Si el servidor deja de contestar, se corta sola al minuto.
- **"Sin herramienta de subida"** --> El Kobo no tiene `curl` ni `nc`, o la URL es `https://` y no hay `curl`. Copiaremos un [curl estático para armv7](https://github.com/stunnel/static-curl/releases) en `.adds/subir-capturas/curl`.
- **`respuesta: ...` en el log** --> Lo que ha contestado el servidor al rechazar una captura. `(nada)` es que no ha contestado.
- **"No hay capturas" pero sí las hay** --> Ajustar `PATRON_CAPTURAS`.
- **Error de configuración de NickelMenu** tras copiar ficheros --> Reiniciar el Kobo.

El log también indica cómo vigila el Kobo las capturas: `activado (modo inotifyd)` o `(modo sondeo)`.

## Cómo funciona

- **`vigilar.sh`** activa el modo captura con NickelDBus, cambia el nombre de la opción del menú reescribiendo `nm/capturas-modo` y vigila la raíz del Kobo con `inotifyd` o, si no lo hay, comprobándola cada segundo sin lanzar procesos.
- **`subir.sh`** sube cada PNG con `PUT` y la cabecera `PW` de copyparty, y solo lo borra si recibe `200` o `201`.
- **`comun.sh`** tiene lo que comparten los dos scripts: configuración, registro, avisos, comprobación del wifi y búsqueda de capturas.
- Los scripts **se ejecutan desde una copia en `/tmp`** para no bloquear la memoria del Kobo si se conecta el USB con el modo captura activo. Al desconectarlo, el vigilante se relanza solo.

## Desinstalar

**Borraremos** los ficheros `subir-capturas`, `capturas-modo` y `energia` de `.adds/nm/` y la carpeta `.adds/subir-capturas`.

Para quitar NickelMenu, crearemos un fichero vacío llamado `uninstall` en `.adds/nm/` y reiniciaremos.

## Opcional - El servidor (copyparty y rclone)

Este apartado **es de libre elección y depende de lo que quiera hacer cada uno**.

En mi caso he hecho un ejemplo sencillo con copyparty para que la subida desde el Kobo se quede en local, dentro de mi homelab. La configuración mínima que uso en copyparty es una cuenta que solo puede subir:

```ini
[accounts]
  kobo: contraseña-del-kobo

[/kobo]
  /ruta/a/capturas-del-kobo
  flags:
    d2d
  accs:
    w: kobo
```

Y desde ahí las muevo a la nube con [rclone](https://rclone.org), de forma periódica o cada vez que llega un fichero:

```bash
rclone move /ruta/a/capturas-del-kobo minube:Capturas --include "*.png" --min-age 15s
```

`--min-age` evita mover capturas a medias, ya que copyparty escribe cada subida con su nombre final mientras la recibe.

En mi caso **acaban en OneDrive, en `Documentos/Kobo/Capturas`**, con la fecha y hora de cada captura en el nombre:

![Capturas subidas a OneDrive](img/Kobo_capturas_subidas.png)

Pero esto es **muy configurable**: se puede usar otro servidor, dejar las capturas donde lleguen o incluso **ejecutar rclone directamente en el Kobo** (tiene versión para ARM) y subirlas a la nube sin un servidor que haga de pasarela como en mi caso. En ese caso habría que adaptar la subida de `subir.sh`.

## Notas

- **No actualices el firmware** si estás en 4.x: con 5.x o 6.x NickelMenu deja de funcionar.

- Con **funda magnética** se puede dejar el modo captura activo sin problema, ya que la funda sigue suspendiendo y despertando el Kobo. Sin funda, **el botón no despierta el Kobo** mientras el modo captura esté activo.

- Si haces una captura **mientras se ve un aviso**, el aviso saldrá en la captura.

- Si el Kobo se reinicia sin usar las opciones del menú, el botón sigue haciendo capturas pero sin avisos ni subida automática. Pulsaremos **"Subir capturas"** para recuperarlos.

- Gracias a [NickelMenu](https://github.com/pgaskin/NickelMenu) (pgaskin), [NickelDBus](https://github.com/shermp/NickelDBus) (shermp), [copyparty](https://github.com/9001/copyparty) (9001) y a la comunidad de [MobileRead](https://www.mobileread.com/forums/forumdisplay.php?f=223).

## Licencia

[MIT](LICENSE)
