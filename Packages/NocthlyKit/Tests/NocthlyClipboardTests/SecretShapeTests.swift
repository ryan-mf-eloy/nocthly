import Foundation
import NocthlyCore
import Testing
@testable import NocthlyClipboard

/// What only looks like a secret has to be refused, and what people copy all day has to be kept. When one of these two
/// tables grows, the other one has to keep passing.
struct SecretShapeTests {
    // MARK: Everyday

    static let everyday: [String] = [
        // People and places
        "Marina", "Marina Alves de Souza", "O'Neill2026", "Rua das Laranjeiras, 210, sala 4 — 22240-006", "1600 Amphitheatre Pkwy, CA 94043",
        "maria.silva2@example.com", "MariaSilva2026@example.com.br", "Maria <maria@example.com>", "@maria_2026", "@Maria2026Souza@mastodon.social",
        "(11) 98765-4321", "+55 11 98765-4321", "+5511987654321", "tel:+5511987654321", "Flamengo1981",
        // Documents and money
        "123.456.789-09", "12.345.678/0001-95", "12.ABC.345/01DE-35", "MG-12.345.678", "R$ 1.250,00", "R$1.250,00", "US$1,299.99", "1.299.000",
        "BR1500000000000010932840814P2", "DE89 3704 0044 0532 0130 00", "DE89370400440532013000", "GB29NWBK60161331926819",
        "35200714200166000187550010000000046550000046", "23793.38128 60007.827136 95000.063305 9 84660000010000",
        "8c1ed6ce-2b1a-4c5e-9d1f-0a9b8c7d6e5f",
        "00020126580014br.gov.bcb.pix0136123e4567-e12b-12d1-a456-4266554400005204000053039865802BR5913Fulano de Tal6008BRASILIA62070503***63041D3D",
        // Orders, tickets, parcels and serial numbers
        "Pedido #48213", "Pedido#12345", "701-1234567-1234567", "MLB3456789012", "8012345678901234", "QC123456785BR", "1Z999AA10123456784",
        "9400111899223197428490", "INV-2024-001-Rev2", "PO-2024-00123", "SKU-49302-XL-Azul", "ABC1D23", "XK7P2Q", "LA8084", "B07XJ8C8F5",
        "ISBN 978-85-333-0227-3", "4006381333931", "350123451234560", "C02XK1ZGJGH5", "SW1A-2AA", "87G8Q2PQ+VX", "G5L-14-DC12",
        // Times, places on a map, measures and formulas
        "15h30", "10h30min-12h15min", "Seg-Sex:9h-18h", "31/12/2026 23:59", "2024-01-01T10:00:00Z", "2026-12-31T23:59:59.123-03:00", "1735689600",
        "1712345678901234", "-23.5505,-46.6333", "40.7128N,74.0060W", "C6H12O6", "K2Cr2O7", "=SUM(A1:B20)", "=PROCV(A2;Plan1!B:C;2;0)",
        "Planilha1!$A$1:$B$20", "100%Algodao",
        // Products and versions
        "iPhone15ProMax", "AirPodsPro2USBC", "iPadOS18.2b3", "macOS26.1", "Windows11Pro", "GeForceRTX5090Ti", "RTX4090Ti-OC24G", "WH-1000XM5",
        "MacBookPro18,3", "Galaxy-S24Ultra", "AppleSiliconM4Max", "Apache-2.0", "v2.4.1-beta.3+build.20260101", "1.2.3", "H.264/AVC+HEVC",
        "gpt-4.1-mini-2025-04-14", "claude-opus-4-5@20251101", "Qwen2.5-Coder-32B-Instruct-GGUF", "stabilityai/stable-diffusion-xl-base-1.0",
        "WPA2-PSK/AES256", "CR2032/BR2032", "Q1/Q2-2026/Rev3", "Sala-203B/Bloco-C",
        // Colours, hashes and identifiers of machines
        "#F4511E", "\"#F4511E\"", "#fff", "rgba(24, 119, 242, 0.5)", "0x7fff5fbff8a0", "ec77f97", "ec77f973396f3ba25ada7878451941b6d6a59a02",
        "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "123E4567-E89B-12D3-A456-426614174000",
        "{123e4567-e89b-12d3-a456-426614174000}", "sha512-Ap+pnyeBdF8iBWQtGxWsnhsB2q2jvPiQKy6yBOdvgvY8wMuM7rhqBhRkhqmxp5rk1lPyvGzp8vKkpPjcKcHfNQ==",
        "sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "192.168.0.1:8080", "fe80::1ff:fe23:4567:890a", "00:1B:44:11:3A:B7",
        "dQw4w9WgXcQ", "nginx-7c5ddbdf54-x2k9q", "01ARZ3NDEKTSV4RRFFQ69G5FAV", "cl9ebqhxk00003b600tymydho", "arXiv:2301.00234v2",
        "10.1038/s41586-020-2649-2",
        // Files and links
        "~/Library/Application Support/Nocthly", "/Users/ana/Projetos/NocthlyKit2/Sources/PainelV2.swift", "C:\\Users\\Ana\\Relatorio2026.docx",
        "IMG_20240101_123456.HEIC", "Relatorio-Final-v2.pdf", "CapturaXy7Zk9.png", "com.apple.dt.Xcode26", "file:///Users/ana/Foto%201.png",
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf",
        "https://docs.google.com/document/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms/edit?usp=sharing#heading=h.4k2Jx9Qw",
        "https://zoom.us/j/93412345678?pwd=QWxhZGRpbjpPcGVuU2VzYW1l", "https://meet.google.com/abc-defg-hij",
        "https://www.amazon.com.br/dp/B07XJ8C8F5/ref=sr_1_3?keywords=fone&qid=1712345678&sr=8-3",
        "https://news.example.com/unsubscribe?u=4539578763621486&token=8f3aB2cD9e", "git@github.com:groue/GRDB.swift.git", "deploy@Server01",
        "ssh://git@example.com:22/repo.git", "www.example.com/Promo2026XyZ", "https://web.archive.org/web/2020/https://example.com/",
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAEAAAAAwCAIAAAAuKetIAAAB3ElEQVR42tXTVU5DURSF4T0wXOpe6i0V3N11PLi7u0tx13nAvskJ4aUnaaDQdbM=",
        // Code
        "let panel = NotchPanel(frame: frame, hiddenFromCapture: true)", "getUserByIDV2", "kCGSSessionSecureInputPID", "NSURLSessionConfiguration",
        "MTLPixelFormatBGRA8Unorm", "AVAudioPCMBuffer2", "x86_64-apple-macosx26.0", "Cp1252ToUtf8Converter", "OAuth2PasswordGrant",
        "max_output_tokens_v2", "Win32_OperatingSystem", "MAX_RETRY_COUNT_2", "content-type-2x", "MainActor.assumeIsolated", "items[0].firstName",
        "Array<Int32>()", "$0.isFileURL", "^[A-Z]{2}\\d{4}$", "{\"id\":1,\"name\":\"Ana\"}", "UInt32($0.count)", "std::vector<Int64>", "index2==Count3",
        "<div class=\"Card2Wide\">", "--max-old-space-size=4096", "Content-Type: application/json", "SELECT id, name FROM users WHERE id = 42;",
        "func signIn(password: String, token: String?) async throws -> User", "const API_KEY = process.env.API_KEY;",
        "let token = try await session.refreshToken(for: user2)", "password = auth[2]", "secret = config.clientSecret2", "\"password\": \"********\",",
        "token: ${{ secrets.GITHUB_TOKEN }}", "Authorization: Bearer <your-token>", "curl -u user:$PASSWORD https://api.example.com/v2/items",
        "DB_PASSWORD=${DB_PASSWORD}", "API_KEY=your-api-key-here-123", "postgres://user:password@localhost:5432/app2", "max_tokens: 4096",
        "export ANTHROPIC_API_KEY=sk-ant-xxxxxxxxxxxxxxxxxxxxxxxx", "sk-ant-…", "AKIA", "sk-cube-grid sk-cube-wrapper sk-folding-cube-container",
        "-----BEGIN CERTIFICATE-----", "-----BEGIN PUBLIC KEY-----", "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl ana",
        // As `ssh-keygen` and the pages of GitHub have it: with the computer or the e-mail at the end.
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl ana@exemplo.com",
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl ana@MacBook-Pro.local\n",
        "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBEmKSENjQEezOmxkZMy7opKgwFB9nkt5YRrYMjNuG5N87uRgg6CLrbo5wAdT/y6v0mKV0U2w0WZ2YB/++Tpockg= ana@exemplo.com",
        "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAICFo/k5LU8863u66YC9eUO2170QduohPURkQnbLa/dczAAAABHNzaDo= ana@exemplo.com",
        // Talking about secrets without telling them
        "A senha é obrigatória.", "Senha alterada: 10h30min", "Esqueci minha senha", "Sua senha expira em 12/05/2026", "Senha: A123, guichê 4",
        "The password must have at least 8 characters.", "Password: min. 8 characters", "Token expires: 2026-01-01", "O segredo: descansar bem.",
        "Secret Santa: Ana2 e Beto", "Senha: P0045", "Senha de atendimento: 0123", "--- PASS: TestParseV2 (0.00s)", "Test pass: 128, fail: 0",
        "https://example.com/list?pass=2&key=nome2026", "Chave Pix: 8c1ed6ce-2b1a-4c5e-9d1f-0a9b8c7d6e5f", "Chave Pix: 11987654321",
        "key: feature_flag_v2_enabled", "cache_key = 'v2:users:123'", "PWD=/Users/ana/app2", "docker login ghcr.io -u ana --password-stdin",
        "mysql -u root -p loja2", "docker run -d --name mysql -p3306:3306 mysql:8", "mkdir -p build2/x", "echo $SENHA | sudo -S apt update", "sshpass -p \"$SENHA2\" ssh ana@host",
        "Tópico: Reunião semanal\nhttps://us02web.zoom.us/j/81234567890\n\nID da reunião: 812 3456 7890\nSenha: 7hJk2L",
        "ID da reunião: 256 123 456 789\nSenha: 482913\nhttps://teams.microsoft.com/meet/256?p=aB3", "ana@exemplo.com\n(11) 98765-4321",
        "ana@exemplo.com Ana2026", "ana@exemplo.com\nbia@exemplo.com", "ana@exemplo.com\nPedido#12345", "maria@example.com:8080", "ana@10.0.0.2",
        // Lists of words and of codes
        "janeiro fevereiro marco abril maio junho julho agosto setembro outubro novembro dezembro",
        "january february march april may june july august september october november december",
        "red orange yellow green blue purple pink brown black white gray silver", "one two three four five six seven eight nine ten eleven twelve",
        "The brief will present your idea, the reason, the plan and what you need to decide.", "this that with from", "amor casa bola gato",
        "SKU-49302\nSKU-49303\nSKU-49304\nSKU-49305", "A1B2C\nD3E4F\nG5H6I\nJ7K8L\nM9N0P", "AB12-CD34-EF56", "2026-0001-0002-0003-0004",
        "RO49 AAAA 1B31 0075 9384 0000", "AT61 1904 3002 3457 3201", "h264 h265 mpeg webm",
        // What services call their things, and packages
        "cus_NffrFeUfNV2Hib", "pi_3MtwBwLkdIwHu7ix28a3tqPa", "user_2NNEqL2nrIRdJ194ndJqAHwEfxC", "chatcmpl-9XhGpQ2mVb9LtRwAbC3dE5fG",
        "react@18.3.1", "@nocthly/kit@1.2.3", "spotify:track:6rqhFgbbKwnb9MLmUQDhG6", "lat=-23.5505&lng=-46.6333", "text-[#1DA1F2]",
        "w-[calc(100%-2rem)]", "#BlackFriday2026", "Terça às 15h30, na sala 2B.", "Reunião movida para quinta-feira.", "🎂", "日本語のテキスト2026Ab",
        // In groups, as keys to an account are written
        "9DC8 5822 9FC7 DD38 854A E2D8 8D81 803C 0EBF CD88", "LA3456 AD4021 G31234 AZ8720 TP0088", "MAT101 FIS102 QUI103 CC201A",
        "IBAN FR14 2004 1010 0505 0001 3M02 606", "184203 184204 184207 184211 184215 184220 184222 184230", "B22A B23A C24B D25C",
        "10Hz 20Hz 50Hz 1kHz 2kHz 5kHz 8kHz 100V", "H7N9 H5N1 H1N1 H3N2 H5N8 H9N2 H7N7 H2N2", "color:#1DA1F2;",
        "08h00-09h40\n10h00-11h40\n13h30-15h10\n15h30-17h10", "sync with this repo", "make html look good", "html json yaml http",
        // What is labelled and is no secret
        "Boarding pass: LA8084", "Season pass: 2026A1B2", "First pass: 1024x768", "ID da reunião: 812 3456 7890\nSenha: 482913",
        "Meeting number: 2345 678 9012\nPassword: pJ3vKd9x2Qs\nhttps://acme.webex.com/meet/ana", "Senha:\nNova senha:\nConfirmar senha:",
        "Campo\tTipo\nsenha\tvarchar(255)\ntoken\tvarchar(64)", "| `password` | string | Required. At least 8 characters |", "password (string): the user's password",
        "password:\n  type: string\n  minLength: 8", "<label for=\"password\">Password</label>", "CACHE_KEY: users_v2_list_by_city", "r_key = PB_DS_V2F(r_val);",
        "How do I use backup codes? Open Settings, choose Backup codes and click Show codes. You get 10 codes with 8 digits each.",
        // More of packages, of code and of drawings
        "npm@^10.9.0", "rsc.io/quote@v1.5.2", "github.com/Masterminds/semver@v3.2.1", "postgresql@16", "width*100", "!user.isAdmin", "$utf8_byte_string",
        "ghcr.io/acme/api@sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "$GOPATH/src/x/y/z", "fill=\"#2684FC\"",
        "f(x)=3x^2+2x-5", "e|---0---3---0---|", "M12,2C6.48,2,2,6.48,2,12s4.48,10,10,10",
        // To be paid, and a company whose number passes for a card
        "1BoatSLRHtKNngkdXEeobR76b53LETtpyT", "TR7NHqjeKQxGTCi8q8ZY4pL6otYgjLj6t", "36825222000190",
        // Near the word password, and not one
        "Senha - Mercado Livre", "Senha - mínimo 8 caracteres", "Password - Office365", "Reset de senha - INC0012345", "Senha de atendimento - A00123",
        "Password hashing - sha256", "Login - Portal2026", "Login e senha - Q3 2026", "Login e senha: 2026", "Login e senha: obrigatórios",
        "Login e senha: veja o e-mail de ontem", "Username and password: see the wiki", "username/password: required", "Email/password: enabled",
        "credentials: 'include'", "Credenciais: em anexo", "Usuário e senha: os mesmos do portal", "Senha incorreta: tentativa 2 de 3",
        "Password policy: NIST800-63B", "Password reset: INC0012345", "senha A00123", "qual a senha do wifi da sala 2?", "a senha é aquela de sempre",
        "verify password argon2", "hash password sha256", "best password manager 2026", "password field2", "pass this along to Ana2024",
        "PASS: test_login_v2", "ok   login2 0.4s\nPASS", "PW: 1500W", "PWM: 25000Hz", "Low pass: 12000Hz", "5GHz: canal 149", "Rede 5GHz: Casa_5G",
        "ana@exemplo.com\nana2024", "ana@exemplo.com\n482913", "ana@exemplo.com\nLA8084", "ana@exemplo.com - ramal 2045", "ana@exemplo.com\tturma2024\t9,5",
        "ana@exemplo.com\niPhone15", "user: ana\nrole: admin2", "user: ana\nabc123def", "Login: ana.souza2", "scp a.txt ana@host.example.com:backup2024",
        "Email\nPassword\nRemember me", "password\nstring\nRequired", "username: string\npassword: string", "Senha: 0123", "Welcome!", "WelcomeScreen2",
        // Turns, algorithms, notes, models, genes and formulas; what is said of a password; and numbers that open nothing
        "Ultima senha: P00456", "Proxima senha: N00012", "password => hash256", "Figura10*", "Capitulo10!", "USB3.2Gen2x2", "W/\"etag\"",
        "W/\"5f3e-Kx9aBz71\"", "NM_000546.6:c.743G>A", "getUserById2", "GetUserById2", "NaHCO3+CH3COOH", "2H2+O2->2H2O", "password1", "Senha: obrigatória",
        "Senha: incorreta", "Password: required", "password: string", "Password: hidden", "Senha: expirada", "Senha: aquela de sempre",
        "Reset de senha: pendente", "Usuário:\nSenha:\nEntrar", "password: password", "pass: true", "Test pass: ok",
        "type: password\nname: senha\nlabel: Senha", "let password: String", "password: str", "Clave: MAT101", "Palabra clave: gato2024", "Clave: A123",
        "Clave de producto: 10101504", "clave única: 482913", "clave primaria: id2", "<input type=\"password\" name=\"senha\" value=\"\">",
        "<input type=\"password\" name=\"senha\" placeholder=\"Digite sua senha com 8 letras\">",
        "<input type=\"hidden\" name=\"csrf_token\" value=\"a8F3kLm29QzXv81LpWq\">", "<option value=\"password\">Senha 2</option>",
        "<key>Password</key>\n<string>Senha</string>", "define('DB_PASSWORD', 'password_here');", "define('DB_PASSWORD', getenv('DB_PASS2'));",
        "[\"password\", \"token2\"]", "fields: [\"password\", \"address2\", \"city\"]", "password: |\n  A regra: 8 caracteres", "# requirepass foobared",
        "redis-cli -h host -a $REDIS_PW ping", "redis-cli ping", "mongosh --port 27017", "zip -r a.zip pasta2", "unzip a.zip -d pasta2024",
        "7z x arquivo.7z -opasta2024", "ldapsearch -x -W -D cn=admin", "smbclient //host/pasta2 -U ana", "htpasswd -c .htpasswd ana2024",
        "az login --use-device-code", "az group list -o table", "openssl req -new -key a.key -out b.csr", "openssl rand -base64 32",
        "mariadb -u root -p loja2", "curl -u ana https://a.example.com:8443", "curl -X POST http://localhost:8080/items2",
        "cat senha.txt | docker login -u ana2 --password-stdin", "482913", "Pedido 482913", "Pedido nº 482913, código de rastreio QC123456785BR",
        "O código tem 6 dígitos.", "Código do produto: 482913", "Código de barras 482913", "código postal 220240",
        "Nota fiscal 482913 emitida em 12/03/2026", "The verification code has 6 digits", "Seu código de verificação expira em 10 minutos",
        "Security code review: PR 482913", "error code 482913", "promo code: VERAO2026", "Your code is on branch fix-482913",
        "ramal 4829\nsala 302\nandar 12", "12345678\n12345679\n12345680\n12345681\n12345682\n12345683\n12345684\n12345685\n12345686\n12345687",
        "20260101\n20260102\n20260107\n20260301\n20260109\n20260110\n20260111\n20260112\n20260212\n20260114",
        "34567890\n35421234\n32228899\n38765432\n34561122\n33445566\n32109876\n31234567\n39998877\n36554433",
        "12051990\n03121985\n25071978\n30011999\n14022001\n09091970\n21031988\n17061995\n28101992\n05041983", "1.234.567.890", "10.0.0.1 10.0.0.2",
        "1234.5678.9012.3456", "3520 0714 2001 6600 0187 5500 1000 0000 0465 5000 0046", "ana@host.example.com:backup2024",
        "deploy@web1.example.com:release2024", "ana@exemplo.com:8080", "Admin1", "Sala10*", "Senha: Mercado Livre", "Password: see below",
        "Tema: senha segura", "A senha: como criar uma boa", "PIN: 4829", "Password: ", "O Passwort: Regeln für 2026", "Das Passwort ist falsch",
        "El mot de passe : 8 caractères minimum", "Mot de passe oublié ?", "Contraseña: mínimo 8 caracteres", "Contraseña olvidada",
        "Bitte Kennwort eingeben", "Kennwort: mindestens 8 Zeichen", "Password dimenticata?", "Password: almeno 8 caratteri", "bestellen Code 482913",
        "Anmeldecode", "O código de verificação do PR 482913 falhou", "Clave interbancaria: 002180700412345678",
        "A1B2C3D4\nA1B2C3D5\nA1B2C3D6\nA1B2C3D7\nA1B2C3D8\nA1B2C3D9\nA1B2C3E0\nA1B2C3E1", "Password policy: strict", "Senha: mudou",
        "Login: ana\nSenha: a mesma", "Password strength: weak", "my password: none", "PR 482913: security code review", "First pass: done",
        "Press pass: Marina",
        // More of all this
        "Senha: ver no cofre", "Senha:\nDigite a senha", "Senha: Netflix e Spotify", "Trocar senha: amanhã", "Senha: 8 a 12 caracteres",
        "Senha do app: em breve", "Conta: 482913-7", "Conta app: 482913", "Banco: 001 Agência: 1234 Conta: 48291-3", "Senha conta: pendente",
        "password: \"string\"", "\"password\": \"string\",", "password: bcrypt", "password: PasswordField", "password: Joi.string().min(8)",
        "password: z.string()", "secret: true", "Password: ••••••••", "Contraseña: olvidé", "Passwort: vergessen", "Passwort: Pflichtfeld",
        "Mot de passe: obligatoire", "Clave: Enter", "Clave del cliente: 48291", "clave: valor", "Clave SAT: 81112100",
        "Clave de acceso: 0903202601179001691900110010010000000011234567813",
        "azul verde vermelho amarelo laranja roxo preto branco cinza rosa marrom bege",
        "perro gato caballo vaca oveja cabra cerdo gallina pato conejo raton leon",
        "chien chat cheval vache mouton chèvre cochon poule canard lapin souris lion", "segunda terça quarta quinta sexta sábado domingo",
        "Der Code für die Tür steht unten: siehe Seite 482913", "Your code: BLACKFRIDAY20", "Your code: 20% off", "Use code 482913 at checkout",
        "Seu código: AMIGO10", "Order confirmation: 482913", "Your order 482913 is confirmed", "Sua reserva 482913 foi confirmada",
        "Código de confirmação da reserva: HMABCDEF12", "Your booking confirmation code: 4829137", "Seu pedido é 482913", "SKU 482913, cor azul",
        "Protocolo: 482913", "CEP 220240", "O CVV é o código de segurança de 3 dígitos", "Two-factor authentication code: enabled",
        "Verification code sent to +55 11 98765-4321", "We sent a verification code to ana@exemplo.com", "curl -u \"$USER:$TOKEN\" https://a.example.com",
        "zip -9 -r a.zip . -P", "openssl x509 -in a.crt -noout -text", "openssl s_client -connect a.com:443", "echo ok | tee a.log",
        "echo \"$PW\" | docker login --password-stdin", "mysql -p", "mongosh \"mongodb://localhost:27017/loja\"", "redis-cli -p 6380",
        "redis-cli -a \"$SENHA\"", "smbclient -L //host -U ana", "define('WP_DEBUG', false);", "define('DB_NAME', 'loja2026');",
        "<input type=\"text\" name=\"nome\" value=\"Ana2024\">", "<input type=\"password\" value=\"\">",
        "<key>CFBundleVersion</key>\n<string>2026</string>", "Tabela12*", "Aula05!", "Capitulo3!", "vol. 4111.22", "200.147.67.142", "1.2.3.4",
        "Rev. 2026.1234", "12.345.678.901", "+55 21 98765 4321", "2026-01-01  2026-01-02", "1000  2000  3000  4000", "1111  2222  3333  4444",
        "4000 4000 4000 4000", "4000.4000.4000.4000", "fetchOrdersByUserId3", "handleClick2", "Password2FAView", "ResetPassword2", "Bemvindo",
        "user: admin", "user: admin\nroles", "root:x:0:0:root:/root:/bin/bash", "username: admin\npassword: (vazio)", "admin\nadmin2\nadmin3",
        "src/libFLAC/*", "cpan/IPC-Cmd/*", "ana@exemplo.com: gato", "ana@exemplo.com:Ana", "git@github.com:ana2024/loja2024.git", "rsync a ana@host:backup2024",
    ]

    @Test(arguments: everyday) func keeps(_ text: String) {
        #expect(SecretShape.reason(for: text) == nil)
    }

    // MARK: Secrets

    struct Secret: Sendable, CustomTestStringConvertible {
        var reason: ClipRefusal.Reason
        var name: String
        var text: String
        var testDescription: String { name }
    }

    static let secrets: [Secret] = {
        func token(_ name: String, _ text: String) -> Secret { Secret(reason: .token, name: name, text: text) }
        func password(_ name: String, _ text: String) -> Secret { Secret(reason: .looksLikePassword, name: name, text: text) }
        let word = Letters.all + "-_", base32 = Letters.upper + "234567"
        let github = made("ghp_", 36), webToken = made("eyJ", 33) + "." + made("eyJ", 60) + "." + made("", 43, of: word)
        let body = made("", 64, of: Letters.all + "+/")
        return [
            Secret(reason: .privateKey, name: "RSA key", text: "-----BEGIN RSA PRIVATE KEY-----\n\(body)\n-----END RSA PRIVATE KEY-----"),
            Secret(reason: .privateKey, name: "OpenSSH key", text: "chave:\n-----BEGIN OPENSSH PRIVATE KEY-----\n\(body)"),
            Secret(reason: .privateKey, name: "encrypted key", text: "-----BEGIN ENCRYPTED PRIVATE KEY-----"),
            Secret(reason: .privateKey, name: "PGP key", text: "-----BEGIN PGP PRIVATE KEY BLOCK-----"),
            Secret(reason: .privateKey, name: "PuTTY key", text: "PuTTY-User-Key-File-3: ssh-ed25519"),

            token("GitHub", github), token("GitHub fine-grained", made("github_pat_", 82, of: Letters.all + "_")), token("GitLab", made("glpat-", 20, of: word)),
            token("Anthropic", made("sk-ant-api03-", 93, of: word)), token("OpenAI", made("sk-proj-", 80, of: word)), token("OpenAI, old", made("sk-", 48)),
            token("Google", made("AIza", 35, of: word)), token("Google client", made("GOCSPX-", 28, of: word)),
            token("Amazon", "AKIA" + made("", 15, of: Letters.upper + "234567") + "7"), token("Slack", "xoxb-" + made("", 11, of: Letters.digits) + made("-", 24)),
            token("Slack address", "https://hooks.slack.com/services/" + made("T", 9) + "/" + made("B", 9) + "/" + made("", 24)),
            token("Stripe", made("sk_live_", 24)), token("npm", made("npm_", 36)), token("Hugging Face", made("hf_", 34, of: Letters.lower)),
            token("Notion", made("ntn_", 46)), token("Linear", made("lin_api_", 40)), token("Figma", made("figd_", 40, of: word)),
            token("SendGrid", made("SG.", 22) + made(".", 43)), token("DigitalOcean", made("dop_v1_", 64, of: Letters.hex)),
            token("Telegram", made("", 10, of: "123456789") + made(":AA", 33, of: word)), token("Mercado Pago", made("APP_USR-", 60, of: Letters.hex + "-")),
            token("web token", webToken), token("age", made("AGE-SECRET-KEY-1", 58, of: "QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L")),
            token("token in quotes", "\"\(github)\","), token("token in an address", "https://example.com/login?t=\(webToken)"),
            token(".env file", "NODE_ENV=production\nPORT=3000\nSTRIPE_KEY=\(made("sk_test_", 24))\nDEBUG=1"),
            token(".env with a key of nobody", "NAME=app\nAPI_KEY=\(made("", 32, of: Letters.hex + "xyz"))\n"),
            token("curl", "curl https://api.example.com/v1/me \\\n  -H \"Authorization: Bearer \(made("", 40))\""),
            token("AWS file", "[default]\naws_secret_access_key = \(made("w", 39, of: Letters.all + "/+"))"),
            token("JSON", "{\"client_id\": \"app\", \"client_secret\": \"\(made("", 32))\"}"),
            token("Twilio", made("SK", 32, of: Letters.hex)),

            Secret(reason: .cardNumber, name: "Visa", text: "4111 1111 1111 1111"), Secret(reason: .cardNumber, name: "Mastercard", text: "5555555555554444"),
            Secret(reason: .cardNumber, name: "Amex", text: "3782 822463 10005"), Secret(reason: .cardNumber, name: "Discover", text: "6011-1111-1111-1117"),
            Secret(reason: .cardNumber, name: "JCB", text: "3530111333300000"), Secret(reason: .cardNumber, name: "Diners", text: "3056 930902 5904"),
            Secret(reason: .cardNumber, name: "Elo", text: "5041111111111113"), Secret(reason: .cardNumber, name: "Elo, another", text: "5066 1111 1111 1113"),
            Secret(reason: .cardNumber, name: "Elo, one more", text: "5095 1111 1111 1118"),
            Secret(reason: .cardNumber, name: "card in a message", text: "O número é 4111 1111 1111 1111, validade 12/30."),

            password("suggested by macOS", "huvzep-9tyrXi-dazbuf"), password("suggested by Chrome", "aB3dE5fG7hJ9kLm"),
            password("Bitwarden", "x7KpQ2mVb9LtRw"), password("with signs", "T9!vKx2mPq#Zr4Wn"), password("short with signs", "k#9Lm2!xQ7"),
            password("with every sign", "g}7Kq/2Zv;H9&xB3t~Lp"), password("base64", made("", 43, of: Letters.all + "+/") + "="),
            password("with line ends", "\n x7KpQ2mVb9LtRw \n"), password("Tr0ub4dor", "Tr0ub4dor&3"), password("word and year", "Casa@2024"),
            password("season", "Summer2026!"), password("letters as signs", "P@ssw0rd123"), password("Portuguese", "S3nh@Forte1"),
            password("said below", "Senha:\nabacate77"), password("said below in an e-mail", "Sua senha provisória é:\r\n\r\nAb12cd34"),
            password("two signs", "A senha é: gato2024"), password("with an aside", "Senha (wifi): gato2024"),
            password("of a long name", "Senha do Wi-Fi da casa da praia: gato2024"), password("cells of a sheet", "Rede\tCasa 2\nSenha\tGato2024"),
            password("cells in Markdown", "| Senha | Gato2024 |"), password("XML", "<user>ana</user>\n<password>Gato2024</password>"),
            password("shorter name", "user: ana\npw: gato2024"), password("passcode", "Passcode: gato2024"),
            password("said in a message", "a senha é flamengo1981"), password("wifi", "Rede: Casa 2\nSenha do wifi: abacate77"),
            password("English message", "The wifi password is tangerine42, enjoy!"), password("Brazilian note", "Netflix\nlogin: ana\nsenha: Gato#Azul"),
            password("login in .env", "DB_USER=app\nDB_PASSWORD=hunter2hunter2\n"), password("only digits, said so", "Senha: 48291037"),
            password("six digits, said so", "A senha é 102030"), password("a new one", "Senha provisória: Mudar#26"),
            password("name and year", "gato*2024"),
            password("short name", "User: ana\nPass: Gato2024"), password("short name in .env", "DB_USER=app\nDB_PASS=hunter2"),
            password("network file", "network={\n  ssid=\"casa\"\n  psk=gato20241\n}"), password("leaked", "senha123"),
            password("with its e-mail", "ana@exemplo.com\nGato2024!"), password("in a list of accounts", "ana@exemplo.com:Gato2024!"),
            password("two of them", "x7KpQ2mVb9LtRw\nR9mQ2xLw7VbTkp"), password("like an address", "P@ssw0rd.2024"),
            // As people send them to each other
            password("dash", "Senha - Gato2024"), password("long dash", "Senha do wifi – gato2024"), password("arrow", "Senha → gato2024"),
            password("dash after a login", "Login: ana - Senha - gato2024"), password("dash in English", "Wifi password - tangerine42"),
            password("no sign", "senha do wifi gato2024"), password("no sign in English", "wifi password tangerine42"), password("in a hurry", "a senha e gato2024"),
            password("no sign after a login", "login ana senha gato2024"), password("this one", "A senha é essa aqui: gato2024"),
            password("both", "Login e senha: ana / gato2024"), password("both in English", "User/pass: ana / gato2024"),
            password("both, with no sign between", "Usuário e senha: ana.souza Mudar@123"), password("both, in lines", "Login e senha:\nana\ngato2024"),
            password("credentials", "Credentials: admin / Gato2024"), password("PW", "SSID: Casa 2\nPW: gato2024"), password("PASS", "USER: ana\nPASS: gato2024"),
            password("band", "Senha 5GHz: a1b2c3d4"), password("other band", "Senha 2,4G: 12345678"), password("network", "Senha rede: gato2024"),
            password("of a site", "Senha Netflix: gato2024"), password("of an account", "Password for ana@exemplo.com: gato2024"),
            password("of a flat", "Senha do apto 302: gato2024"), password("four digits after a login", "User: admin, Pass: 1234"),
            password("four digits of a card", "Senha do cartão: 4829"), password("below its name", "Username\nana\nPassword\nGato2024"),
            password("below the e-mail", "Netflix\nana@exemplo.com\ngato2024"), password("beside the e-mail", "ana@exemplo.com / gato2024"),
            password("below the login", "Login: ana\ngato2024"), password("first day at work", "Welcome1!"), password("zero for an o", "Passw0rd"),
            password("space of a page", "Senha:\u{a0}abacate77"), password("sshpass", "sshpass -p 'gato2024' ssh ana@host"),
            password("sudo", "echo 'gato2024' | sudo -S apt update"), password("docker", "docker login -u ana -p gato2024"),
            password("mysql", "mysql -u root -pgato2024 loja"), password("option", "tool login --user ana --password gato2024"),
            password("next to an invitation, and too long for one", "https://zoom.us/j/812\nSenha do cofre: x7KpQ2mVb9LtRw"),
            password("far from an invitation", "https://zoom.us/j/812\n" + String(repeating: "Uma linha da pauta.\n", count: 40) + "Senha: gato2024"),

            Secret(reason: .privateKey, name: "12 words", text: "legal winner thank year wave sausage worth useful legal winner thank yellow"),
            Secret(
                reason: .privateKey, name: "12 words, numbered",
                text: "1. Legal\n2. Winner\n3. Thank\n4. Year\n5. Wave\n6. Sausage\n7. Worth\n8. Useful\n9. Legal\n10. Winner\n11. Thank\n12. Yellow"
            ),
            Secret(
                reason: .privateKey, name: "24 words in a note",
                text: "Minha carteira:\nletter advice cage absurd amount doctor acoustic avoid letter advice cage absurd "
                    + "amount doctor acoustic avoid letter advice cage absurd amount doctor acoustic bless"
            ),
            token("setup link", "otpauth://totp/Example:ana?secret=\(made("", 16, of: base32))"), token("setup key", "K5" + made("", 14, of: base32)),
            token("setup key in groups", "jbsw y3dp ehpk 3pxp k5xw 2zlo mfzx aylt"), token("password for an app", "xkqz\u{a0}rbvd\u{a0}plmw\u{a0}tnhc"),
            token("Wi-Fi code", "WIFI:S:Casa;T:WPA;P:gato2024;;"), token("Tailscale", made("tskey-auth-", 30)),
            token("backup codes", "GitHub recovery codes\n4f3a2-9c8d1\n77e0b-1a2b3\n0c9e1-d47f2\n5b8a3-e61c0"),
            token("key of a disk", (1...6).map { made("", 4, of: Letters.upper + Letters.digits, seed: $0) }.joined(separator: "-")),
            token("BitLocker", (1...8).map { made("", 6, of: Letters.digits, seed: $0) }.joined(separator: "-")),
            token("key of Firefox", "VJPV 0H4K 7YMC 9RT1 E8XQ 3ZWN K0D6 5SBG"), token("key of Matrix", "EsTc 5rr1 4dhL Kq7w Zt2m Wb9P oXrU 3nVh Ya6J fDe8 sGkM 1pQi"),
            token("backup codes in capitals", "CÓDIGOS DE BACKUP\n4F3A29C8\n77E0B1A2\n0C9E1D47\n5B8A3E61\n90D1F2A3\nB7C6E5D4"),
            token("backup codes with numbers", "SAVE YOUR BACKUP CODES\n1. 1234 5678\n2. 2345 6789\n3. 3456 7890\n4. 4567 8901\n5. 5678 9012"),
            token("key of a wallet", "Private key: 0x\(made("", 64, of: Letters.hex))"), token("key of an app in YAML", "ENCRYPTION_KEY: \(made("", 64, of: Letters.hex))"),
            token("key of an app", "ENCRYPTION_KEY=\(made("", 64, of: Letters.hex))"), token("key said so", "Chave: \(made("", 24))"),
            password("database", "postgres://app:s3gr3d0x@db.example.com:5432/app"), password("curl login", "curl -u ana:abacate77 https://api.example.com"),
        ]
    }()

    @Test(arguments: secrets) func refuses(_ secret: Secret) {
        #expect(SecretShape.reason(for: secret.text) == secret.reason)
    }

    /// As people, pages, files and services write them, in the languages of the app and in those beside them.
    static let written: [String] = [
        "Senha app: 482913", "Senha banco: 482913", "password's gato2024", "The wifi password's gato2024", "The wifi password’s gato2024",
        "ana@exemplo.com:gato2024", "ana@exemplo.com:gato2024\nbia@exemplo.com.br:Praia1998", "user: admin\nadmin123", "login: root\nroot2024", "Password1",
        "Bemvindo1", "Welcome1", "senha: flamengo", "Senha: flamengo", "Login: ana\nSenha: flamengo", "Password: butterfly",
        "Wifi: Casa 2\nSenha do wifi: abacaxi", "Seu código de verificação é 482913", "482913 é seu código de verificação do Instagram",
        "G-482913 is your Google verification code.", "Your verification code is: 482 913", "Seu código é 482913", "Your code is 482913. Don't share it.",
        "Código de segurança: 482913", "<#> Your OTP is 482913", "Tu código de verificación es 482913", "Votre code de vérification est 482913",
        "Ihr Bestätigungscode lautet: 482913", "Il tuo codice di verifica è 482913", "Clave: gato2024", "Contraseña: gato2024", "La clave es gato2024",
        "Clave del wifi: gato2024", "Mot de passe : gato2024", "Mot de passe wifi : gato2024", "mdp: gato2024", "Kennwort: gato2024",
        "Das WLAN Passwort ist gato2024", "Passwort: sommer", "Codice di accesso: gato2024", "Password del wifi: gato2024", "Password: farfalla",
        "Usuario y contraseña: ana / gato2024", "Identifiant et mot de passe : ana / gato2024", "Benutzername und Passwort: ana / gato2024",
        "Código de acesso: 482913", "Wachtwoord: gato2024", "<input type=\"password\" name=\"senha\" value=\"gato2024\">",
        "<add key=\"DbPassword\" value=\"gato2024\"/>", "<key>Password</key>\n\t<string>gato2024</string>", "<entry key=\"password\">gato2024</entry>",
        "define('DB_PASSWORD', 'gato2024');", "define( \"DB_PASSWORD\", \"gato2024\" );", "props.setProperty(\"db.password\", \"gato2024\");",
        "requirepass gato2024", "redis-cli CONFIG SET requirepass \"gato2024\"", "password: |\n  gato2024", "password: >-\n    gato2024",
        "redis-cli -h host -a gato2024 ping", "mongosh \"mongodb://host/db\" -u ana -p gato2024", "zip -r -P gato2024 a.zip pasta",
        "unzip -P gato2024 a.zip", "7z a -pgato2024 a.7z pasta", "ldapsearch -x -D cn=admin -w gato2024 -b dc=ex", "smbclient //host/pasta -U ana%gato2024",
        "htpasswd -cb .htpasswd ana gato2024", "htpasswd -nbB ana gato2024", "az login -u ana@exemplo.com -p gato2024",
        "openssl enc -aes-256-cbc -in a -out b -k gato2024", "openssl rsa -in k.pem -passin pass:gato2024", "mariadb -u root -pgato2024 loja",
        "curl -uana:gato2024 https://a.example.com", "echo gato2024 | docker login -u ana --password-stdin", "echo \"root:gato2024\" | chpasswd",
        "Use 482913 as your verification code", "Seu código de verificação do Instagram é 482913.",
        "Senha email: gato2024", "Senha do cofre: 482913", "Senha roteador: Casa#1998", "a senha do wifi é: tubarao", "SSID: Casa\nSenha: tubarao",
        "usuario: ana\ncontraseña: mariposa", "E-mail: ana@exemplo.com\nSenha: tubarao", "login ana / senha: tubarao", "Contraseña del wifi: delfin77",
        "La contraseña es delfin77", "Mot de passe du wifi : dauphin77", "Le mot de passe est dauphin77", "WLAN-Passwort: delfin77",
        "Das Kennwort lautet delfin77", "La password è delfino77", "Utente: ana\nPassword: delfino77", "Seu código de acesso é 482913",
        "O código de verificação é: 482913. Não compartilhe.", "WhatsApp: seu código de confirmação é 482-913", "482913 is your Facebook confirmation code",
        "Your OTP: 482913", "define('DB_PASS', 'delfin77');", "<property name=\"password\" value=\"delfin77\"/>", "<user password=\"delfin77\"/>",
        "masterauth delfin77", "DB_PASSWORD: |-\n    delfin77", "mysqldump -u root -pdelfin77 loja", "mongosh --username ana --password delfin77",
        "7za x a.7z -pdelfin77", "curl -s -uana:delfin77 https://a.com", "printf 'delfin77' | podman login -u ana --password-stdin",
        "echo 'ana:delfin77' | sudo chpasswd", "openssl enc -d -aes256 -pass pass:delfin77 -in a", "Password1!", "Bienvenido1", "Willkommen1",
        "root@exemplo.com:delfin77",
    ]

    @Test(arguments: written) func refusesWhatSaysThatItIsAPassword(_ text: String) {
        #expect(SecretShape.reason(for: text) == .looksLikePassword)
    }

    @Test(arguments: [
        "4111.1111.1111.1111", "4111  1111  1111  1111", "4111 1111 1111 1111 12/30 123",
    ]) func aCardIsWrittenInManyWays(_ text: String) {
        #expect(SecretShape.reason(for: text) == .cardNumber)
    }

    @Test(arguments: [
        "12345678\n84930215\n09382716\n55102938\n71029384\n38475610\n62910384\n20394857\n94857102\n47561029",
        "1234 5678\n8493 0215\n0938 2716\n5510 2938\n7102 9384\n3847 5610\n6291 0384\n2039 4857\n9485 7102\n4756 1029",
        "bbac4560\nf7e6f121\n09a8b7c6\n5d4e3f21\n1a2b3c4d\n8e7f6a5b\nc3d4e5f6\n7a8b9c0d",
    ]) func codesWithoutATitleAreKnownByTheirForm(_ text: String) {
        #expect(SecretShape.reason(for: text) == .token)
    }

    /// Two labels in a short text have the same around them, which is all of it, and are not the same.
    @Test func theSecondLabelOfAShortTextIsReadToo() {
        #expect(SecretShape.reason(for: "form[.token] = \"export TOKEN=github_pat_1\"") == .token)
    }

    /// Words of each list, taken by chance.
    @Test(arguments: [
        ("Spanish", "tilde trepar tigre ganar fruta usuario función charla tener nobleza ebrio centro"),
        ("Spanish, with the accent apart", "tilde trepar tigre ganar fruta usuario funcio\u{301}n charla tener nobleza ebrio centro"),
        ("French", "augurer rejeter tarder éloge agile bonbon bitume artériel extraire horloge aplanir torse"),
        ("Italian", "prassi tabulato idra malafede ovunque zuppa acuto chirurgo trachea odorare simulato cespo"),
        ("Portuguese", "1. inerente\n2. moldura\n3. goiaba\n4. lotado\n5. amenizar\n6. bifurcar\n7. chocalho\n8. reenvio\n9. chinelo\n10. luneta\n11. quadra\n12. beliscar"),
        ("Czech", "biolog adresa mosaz mnich datum vzkaz sladidlo subtropy trubec dudek mandle opakovat"),
        ("Japanese", "なげる　かほご　てすり　とまる　いきる　ふうけい　くせん　げつようび　そがい　きちょう　あらわす　おいしい"),
        ("Korean", "학기 홀로 비명 산길 특수 삼월 물체 초콜릿 주름 명령 지능 최근"),
        ("simplified Chinese", "困 一 猪 俄 二 顺 旧 恨 半 军 犯 免"),
        ("traditional Chinese", "毅 奇 動 彎 婚 膽 收 美 段 弦 途 十"),
    ]) func aRecoveryPhraseIsKnownInEveryLanguage(language: String, phrase: String) {
        #expect(SecretShape.reason(for: phrase) == .privateKey)
        // One word less is no phrase.
        let words = phrase.split(whereSeparator: \.isWhitespace)
        #expect(SecretShape.reason(for: words.dropLast(language == "Portuguese" ? 2 : 1).joined(separator: " ")) == nil)
    }

    @Test func aColumnThatSaysTheSameInEveryRowIsNoPhrase() {
        #expect(SecretShape.reason(for: Array(repeating: "open\nopen\nclose", count: 10).joined(separator: "\n")) == nil)
    }

    @Test func aRecoveryPhraseIsOfOneLanguage() {
        let words = "tilde trepar tigre ganar fruta usuario biolog adresa mosaz mnich datum vzkaz"
        #expect(SecretShape.reason(for: words) == nil)
    }

    /// Chance makes a few that read like a word. What password managers copy was refused before it came to this.
    @Test(arguments: [
        (length: 14, letters: Letters.all, least: 90), (15, Letters.all + "-_.:!", 87), (16, Letters.all + "!@#$%^&*", 95), (20, Letters.all, 93),
        (20, Letters.all + "!@#$%^&*", 96), (32, Letters.all, 98),
    ]) func refusesWhatAGeneratorMakes(length: Int, letters: String, least: Int) {
        let refused = (0..<1_000).count { SecretShape.reason(for: made("", length, of: letters, seed: UInt64($0))) != nil }
        #expect(refused >= least * 10)
    }

    @Test func aBigTextIsLookedAtWhole() {
        let text = String(repeating: "Uma linha comum de um registro, com 12 números e /um/caminho.\n", count: 4_000)
        #expect(SecretShape.reason(for: text) == nil)
        #expect(SecretShape.reason(for: text + made("ghp_", 36)) == .token)
    }

    /// Each of these made a rule read the rest of the line again at every step: minutes for what is read here in a blink.
    /// One at a time, or they leave no processor for the tests that wait for something.
    @Test(.serialized, .timeLimit(.minutes(1)), arguments: [
        "senha ", "pw 1 ", "senha a1: ", "login e senha: 1 ", "email: a1 ", "curl ", "curl x \\\n", "mysql ", "docker login ", "sshpass ", "sudo -S ", "echo a | sudo -S ", "SG.", "eyJ.", "xoxe.", "sntrys_=", "whsec_=",
        "_KEY=", "key: 1 ", "senha:", "htpasswd -n ", "define('password', ",
    ]) func theSameStartOverAndOverIsReadOnce(_ start: String) {
        #expect(SecretShape.reason(for: String(repeating: start, count: 25_000 / start.utf8.count)) == nil)
    }

    @Test func aCommandIsReadAfterAnotherInTheSameLine() {
        #expect(SecretShape.reason(for: "curl -s https://a.example.com | jq . && curl -u ana:abacate77 https://b.example.com") == .looksLikePassword)
        #expect(SecretShape.reason(for: "sudo -S true; echo 'gato2024' | sudo -S apt update") == .looksLikePassword)
    }
}
