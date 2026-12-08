# Maquina para iPhone

La aplicación muestra los chats e hilos de tus bots de Maquina. Puedes enviar mensajes, detener un encargo y responder preguntas y permisos desde el iPhone. Los pagos y las credenciales de la bóveda se revisan en el ordenador.

## Emparejar

1. En Maquina de escritorio, abre **Ajustes → Conexiones → App móvil** y pulsa **Generar código QR**.
2. En el iPhone, abre Maquina y pulsa **Escanear código QR**. También puedes copiar el enlace del ordenador y pegarlo en la app. Cada invitación caduca en cinco minutos y se usa una sola vez.
3. Mantén Maquina abierta en la PC y conectada a internet. El iPhone puede estar en datos móviles u otra red Wi-Fi. Al generar el QR, Maquina comprueba que está en línea con el servicio de enlace de Iroh.

La conexión por los relés públicos de Iroh está cifrada de extremo a extremo. El QR contiene la identidad criptográfica de la PC y el iPhone guarda su propia clave en el llavero. El emparejamiento sigue funcionando si cambia la dirección IP. Puedes desvincular un iPhone o desactivar todo el acceso en Ajustes. Si ya usabas la versión de red local, actualiza las dos apps y genera un QR nuevo.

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
