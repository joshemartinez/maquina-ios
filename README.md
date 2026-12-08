# Maquina para iPhone

La aplicación muestra los chats e hilos de tus bots de Maquina. Puedes enviar mensajes, detener un encargo y responder preguntas y permisos desde el iPhone. Los pagos y las credenciales de la bóveda se revisan en el ordenador.

## Emparejar

1. En Maquina de escritorio, abre **Ajustes → Conexiones → App móvil** y pulsa **Generar código QR**.
2. En el iPhone, abre Maquina y pulsa **Escanear código QR**. También puedes copiar el enlace del ordenador y pegarlo en la app. Cada invitación caduca en cinco minutos y se usa una sola vez.
3. Permite el acceso a la red local cuando iOS lo solicite. El ordenador debe mantener Maquina abierta. Usa la misma red Wi-Fi o conecta ambos dispositivos a una VPN privada y escribe la IPv4 del ordenador en esa VPN antes de generar el QR. Maquina escucha en el puerto TCP `47617` de la dirección elegida. Si el cortafuegos bloquea la conexión, permite ese puerto para Maquina en la red privada.

Puedes desvincular un iPhone desde el ordenador o desactivar todo el acceso móvil. Si cambia la dirección del ordenador, vuelve a generar el código con la nueva dirección y empareja de nuevo. La conexión autentica al ordenador con la huella TLS del QR y guarda la clave del dispositivo en el llavero de iOS.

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

En un Mac con Xcode y XcodeGen, ejecuta `xcodegen generate` en esta carpeta y abre `MaquinaMobile.xcodeproj`. Para instalar en un iPhone, elige tu equipo en **Signing & Capabilities**, selecciona el iPhone como destino y ejecuta **Run**. Si el identificador `dev.maquina.mobile` no está disponible para tu cuenta, usa uno propio. El destino mínimo es iOS 17.
