# Precios TCG

App personal para ver precios de producto sellado de Pokémon en tiendas españolas y recibir un aviso en el móvil cuando algo baja de precio.

## Puesta en marcha (una sola vez)

**1. Avisos en el móvil.** Instala la app gratuita **ntfy** (Google Play o App Store). Pulsa **+** y suscríbete a un nombre largo e inventado, por ejemplo `cartas-` seguido de 15 letras y números al azar. Ese nombre funciona como una contraseña: quien lo sepa puede leer tus avisos.

**2. Repositorio.** Crea una cuenta en <https://github.com>, pulsa **New repository**, ponle `precios-pokemon` y déjalo en **Public** (hace falta para que la web sea gratis). En la página del repositorio vacío, pulsa **uploading an existing file** y arrastra **todo el contenido** de esta carpeta, incluida la carpeta `.github`. Pulsa **Commit changes**.

Comprueba que en la lista de archivos aparece `.github`. Si falta: **Add file > Create new file**, escribe como nombre `.github/workflows/precios.yml` y pega dentro el contenido de ese archivo.

**3. Conectar ntfy.** En el repositorio: **Settings > Secrets and variables > Actions > New repository secret**. Nombre: `NTFY_TOPIC`. Valor: el nombre que inventaste en el paso 1. No lo escribas en ningún archivo, porque el repositorio es público.

**4. Publicar la app.** **Settings > Pages > Branch: main, / (root) > Save**. Después ve a **Actions > Actualizar precios > Run workflow** y comprueba que termina en verde. La app estará en `https://TU-USUARIO.github.io/precios-pokemon/`.

**5. Clave para crear avisos desde el móvil.** En GitHub, pulsa tu foto y ve a **Settings > Developer settings > Personal access tokens > Fine-grained tokens > Generate new token**.
- *Repository access*: **Only select repositories** > `precios-pokemon`
- *Permissions > Repository permissions > Contents*: **Read and write**. Nada más.
- *Expiration*: la que prefieras. Cuando caduque tendrás que crear otra.

Copia la clave (`github_pat_…`) y pégala en la app, en **Ajustes**.

**6. Instalarla en el móvil.** Abre la dirección en Chrome (Android) o Safari (iPhone) y elige **Añadir a pantalla de inicio**. En iPhone, pega la clave después de instalarla, desde la app ya instalada.

**7. Prueba.** Crea un aviso con un precio por encima del actual en un producto disponible. Debería llegarte la notificación en unos minutos. Luego bórralo.

## Qué conviene saber

- Los avisos comparan tu límite con el precio del producto, **sin envío**.
- El envío que muestra la app es a **península**, comprando solo ese producto. Las tarifas se copiaron de cada web el 16/12/2026 y no se actualizan solas: se cambian en `tiendas.json` (`coste` y `gratis`).
- El precio por sobre solo sale cuando el nombre dice cuántos trae, o en bundles (6) y sobres sueltos.
- Los precios se leen cada 3 horas. GitHub puede retrasar alguna pasada.
- Cada aviso llega una vez. Se repite si el precio baja aún más, o si el producto se agota o sube y después vuelve a cumplir tu límite.
- El repositorio es público: cualquiera puede ver tu lista de avisos, pero no tu clave ni tu nombre de ntfy.
- Si una tienda falla, la app conserva sus últimos precios y lo indica en **Ajustes**.

## Añadir tiendas

Se editan en `tiendas.json`. Sirven las tiendas Shopify (si `https://tienda/products.json` muestra datos) y las WooCommerce que abran `https://tienda/wp-json/wc/store/v1/products`.
