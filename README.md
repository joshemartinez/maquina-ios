# Maquina para iPhone

Tus agentes de Maquina en el iPhone. Todo ocurre en tu computadora; el teléfono es la forma de hablar con ella.

- **Agentes**: todos los agentes de tus computadoras en una lista, con conversaciones, archivos, las herramientas que usa cada respuesta, permisos y preguntas, grupos, voz en vivo, modelo, memoria, habilidades y conexiones.
- **Código**: los espacios y pestañas de la terminal, con sus agentes de programación, los cambios del proyecto y la terminal en vivo.
- **Rutinas**: lo que tus agentes hacen solos, cuándo toca y cómo fue.
- **Ajustes**: computadoras, avisos, Face ID, sonidos.

Los pagos y las credenciales de la bóveda se aprueban en la computadora.

## Conectar

1. La primera vez, la app pregunta cómo conectarse. **Desde cualquier lugar** funciona con cualquier Wi-Fi o datos móviles. **Solo por mi red privada** usa Tailscale en los dos equipos y no pasa por servidores de enlace.
2. En la computadora, abre **Ajustes → Conexiones → App móvil**, pulsa **Generar código QR** y escanéalo. También puedes pegar el enlace. Cada código caduca en cinco minutos y se usa una sola vez.
3. Deja Maquina abierta en la computadora. La forma de conectarse se cambia después en Ajustes, sin otro QR.

Las dos formas van cifradas de extremo a extremo entre la clave de la computadora, que viaja en el QR, y la del iPhone, que se crea en él y se guarda en su llavero. En la conexión directa los equipos se hablan sin intermediarios cuando sus redes lo permiten; si no, un enlace público de Iroh reenvía paquetes que no puede leer. Los iPhone emparejados con una versión anterior deben escanear un QR nuevo.

## Descargas e instalación

Las compilaciones están en [Releases](../../releases). Inicia sesión en GitHub para acceder a las descargas de este repositorio privado.

- `Maquina-iOS.ipa` es la compilación firmada para los iPhone registrados en el perfil Ad Hoc. Usa Apple Configurator o Device Hub para instalarla.
- `Maquina-iOS-unsigned.ipa` es el paquete de iPhone pendiente de firma. iOS requiere la firma y un perfil válido para instalarlo.
- `Maquina-iOS-simulator.zip` contiene la app para el simulador de Xcode.

## Firma Ad Hoc en GitHub Actions

Registra el identificador `dev.maquina.mobile` con tu equipo de Apple. Crea un certificado Apple Distribution y un perfil Ad Hoc que lo incluya, junto con los iPhone en los que se va a instalar la app.

Guarda estos valores en [Settings → Secrets and variables → Actions](../../settings/secrets/actions).

| Secreto | Valor |
| --- | --- |
| `IOS_SIGNING_P12_BASE64` | Certificado y clave privada exportados como `.p12`, en Base64 |
| `IOS_SIGNING_P12_PASSWORD` | Contraseña del archivo `.p12` |
| `IOS_PROVISIONING_PROFILE_BASE64` | Perfil Ad Hoc `.mobileprovision`, en Base64 |

En [Actions → Maquina iOS](../../actions), pulsa **Run workflow** desde `main` y marca **signed**. GitHub compila con el Xcode estable más reciente disponible en el ejecutor, prueba en el simulador y publica el IPA en Releases.

## Instalar desde Xcode

En un Mac con Xcode y XcodeGen, ejecuta `xcodegen generate` en esta carpeta y abre `MaquinaMobile.xcodeproj`. Para instalar en un iPhone, elige tu equipo en **Signing & Capabilities**, selecciona el iPhone como destino y ejecuta **Run**. Si el identificador `dev.maquina.mobile` no está disponible para tu cuenta, usa uno propio. El destino mínimo es iOS 17.5.
