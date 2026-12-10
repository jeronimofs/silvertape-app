# Plano de Implementação — SilverTape (Flutter)

> **Referência normativa:** [README.md](./README.md)  
> **Licença:** [PolyForm Noncommercial License 1.0.0](./LICENSE)  
> **Identidade visual:** Interface unificada multiplataforma (claro e escuro), sem divergência de componentes nativos (Cupertino vs. Material).

---

## 1. Visão Geral & Objetivos

Construir o **SilverTape** em **Flutter / Dart** a partir de uma única base de código para **iOS, iPadOS, macOS, Android, ChromeOS, Windows e Linux**, unificando as especificações anteriores de Android e iOS com três pilares:

1. **Resumo 100% on-device com cascata de motores:** usar a API de LLM local do sistema operacional quando disponível (Apple Foundation Models / Android Gemini Nano via ML Kit GenAI); caso contrário, baixar e executar **`llama.cpp` (ou equivalente) com modelo Qwen 4-bit GGUF** (`Qwen3-1.7B` ou `Qwen2.5-1.5B-Instruct`, Apache-2.0) via `dart:ffi`.
2. **Interface unificada entre todos os sistemas:** um único design system (`SilverTapeTheme`) em Flutter com suporte a tema **Claro** e **Escuro**, adaptando apenas a disposição espacial (barra inferior em telas estreitas; rail lateral em tablets e desktops).
3. **Privacidade e licenciamento estritos:** zero telemetria, zero perfilamento, respeito *fail-closed* a opt-outs de IA, dependências exclusivamente permissivas (MIT, Apache-2.0, BSD-2/3, ISC, zlib) e código sob PolyForm Noncommercial 1.0.0.

---

## 2. Identidade Visual (`SilverTapeTheme`)

Conceito aprovado: **"Editorial Calmo & Prata Fosca"** — superfícies limpas com bordas finas (`1px`), alto contraste tipográfico para leitura de resumos e acento azul-ardósia sóbrio.

### Tokens de Cor

| Token | Tema Claro (*Paper & Silver*) | Tema Escuro (*Obsidian & Brushed Silver*) | Uso |
|---|---|---|---|
| `background` | `#F6F6F3` | `#0E1014` | Fundo principal da janela/tela |
| `surface` | `#FFFFFF` | `#161920` | Cards, barras, painéis |
| `surfaceAlt` | `#EDEDE8` | `#1E232D` | Campos secundários, chips, trilhos |
| `border` | `#E2E2DC` | `#272D39` | Divisores e bordas `1px` |
| `textPrimary` | `#141517` | `#F0F2F5` | Títulos e corpo dos resumos |
| `textSecondary` | `#5F6368` | `#98A0AC` | Handles, horários, metadados |
| `accent` | `#2F5D8A` | `#73A7DE` | Ações primárias, links, seleção |
| `danger` | `#C92A2A` | `#FF6B6B` | Lista vermelha (opt-out de IA), cancelar |
| `success` | `#2B8A3E` | `#51CF66` | Status elegível / execução local |

### Regras de Layout & Tipografia
- **Raios:** `16px` em cards principais, `12px` em botões/inputs, `999px` em pílulas de status.
- **Tipografia:** Sans limpa e legível para conteúdo + fonte monoespaçada para contadores de caracteres, hashes SHA-256 e métricas.
- **Responsividade:**
  - `< 720px` (telefones): barra de navegação inferior (5 abas: Digest, Seguindo, Explorar, Postar, Ajustes).
  - `>= 720px` (iPadOS, macOS, Windows, Linux, ChromeOS): rail lateral persistente + coluna de leitura com largura máxima confortável (~`680px`).
- **Regra de ouro:** não usar `Cupertino*` ou estilos específicos por `Platform.isIOS` / `Platform.isAndroid` para alterar o visual dos controles.

---

## 3. Arquitetura de Pacotes

```text
silvertape-app/
├── packages/
│   ├── fediverse_kit/       # Dart puro: cliente Mastodon v1/v2, OAuth+PKCE, Link pagination, rate limiter
│   ├── content_kit/         # Dart puro: HTML→spans, OptOutMatcher, ThreadSplitter, clustering, token budget
│   └── summarization_kit/   # Dart + FFI/channels: SummarizationEngine, EngineSelector, llama.cpp, mock, pipeline
├── native/
│   └── llama_cpp/           # Submódulo/fonte pinada do llama.cpp + wrapper C/C++ (libsilvertape_llm)
├── lib/                     # App Flutter: SilverTapeTheme, telas, SQLite/Drift, secure storage, ModelStore, l10n
├── shared/                  # OptOutPatterns.json, corpus de opt-out, templates de prompt, vetores de teste
├── ios/ macos/ android/ windows/ linux/
└── docs/                    # DECISIONS.md, BENCHMARKS.md
```

---

## 4. Fases de Implementação

### Fase 0 — Esqueleto do Repositório, Governança & CI
- **Entregáveis:**
  - Workspace Dart/Flutter (`pubspec.yaml`) com os pacotes `fediverse_kit`, `content_kit` e `summarization_kit`.
  - Documentos obrigatórios: `CONTRIBUTING.md` (com cláusula de permissão comercial ao licenciante), `PRIVACY.md`, `BUILDING.md`, `THIRD_PARTY_NOTICES.md`, `docs/DECISIONS.md`, `docs/BENCHMARKS.md`.
  - Cabeçalho de licença PolyForm Noncommercial 1.0.0 em todos os arquivos-fonte.
  - Workflow `.github/workflows/ci.yml` rodando `dart test`, `flutter test`, `flutter analyze` e checagem automática garantindo que `summarization_kit` não importa bibliotecas de rede.
- **Critério de pronto:** CI verde no esqueleto vazio.

### Fase 1 — `fediverse_kit` (Rede, Protocolo & OAuth)
- **Entregáveis:**
  - Interface `FediverseBackend` e implementação `MastodonApiBackend`.
  - Normalização de domínio/handle (RFC 3986, IDNA/punycode) e WebFinger (RFC 7033).
  - Descoberta de instância (`/api/v2/instance`, fallback `/api/v1/instance`, `/.well-known/nodeinfo`).
  - OAuth 2.0 + PKCE `S256` (RFC 6749, 7636, 8252, 8414) via navegador do sistema (`ASWebAuthenticationSession`, Custom Tabs, navegador + loopback/URI scheme no desktop) e revogação (`POST /oauth/revoke`).
  - Paginação por cabeçalho `Link` (RFC 8288), backoff para `429` + `X-RateLimit-*` + `Retry-After` e decodificação JSON tolerante.
- **Verificação:** suíte de testes unitários com servidor HTTP mockado cobrindo OAuth/PKCE, paginação, `429` e campos ausentes.

### Fase 2 — `SilverTapeTheme`, Contas & Shell Responsivo
- **Entregáveis:**
  - Implementação completa do `SilverTapeTheme` (Claro e Escuro) e componentes base (cards, pílulas, botões, headers, estados vazios/carregamento/erro).
  - Navegação adaptativa (barra inferior vs. rail lateral).
  - Armazenamento seguro de tokens por plataforma (Keychain, Android Keystore, Credential Manager/DPAPI, libsecret), sem backup em nuvem.
  - Modelo `Account` indexado por `(serverHost, accountID)`, `AccountContext` explícito e seletor de contas no topo.
- **Verificação:** testes de widget validando alternância claro/escuro, layout `< 720px` e `>= 720px`, e fluxo de múltiplas contas (incluindo tratamento de `401`).

### Fase 3 — `content_kit` & Tela Seguindo (Lista Vermelha)
- **Entregáveis:**
  - Conversor tolerante de HTML-subset para texto plano + spans (`TextSpan` na UI).
  - `OptOutMatcher` determinístico (*fail-closed*, NFKC, sem acentos, ciente de fronteira de palavra) + `shared/OptOutPatterns.json` + corpus de testes (`>= 150` positivos e `>= 150` negativos em `>= 6` idiomas).
  - Tela **Seguindo** com filtro segmentado (`Todos / Resumidos / Não resumidos`), destaque em vermelho + ícone `⊘` + trecho do perfil que causou a exclusão + exclusão manual.
  - `ThreadSplitter` com contagem fiel ao Mastodon (URL = 23, menção local, emoji `:shortcode:`, `characters` para grafemas) + testes randomizados/de propriedade.
  - Clustering determinístico (threads conectadas por `in_reply_to_id` + bundles por autor) e estimativa de orçamento de tokens.
- **Verificação:** `dart test` passando 100% do corpus de opt-out, clustering e invariantes do `ThreadSplitter`.

### Fase 4 — Pipeline de Digest & `MockSummarizationEngine`
- **Entregáveis:**
  - Banco local SQLite/Drift com tabelas de contas seguidas, marcadores (`lastSeenStatusID`, `lastCheckedAt`), itens de digest (expiração configurável, padrão 14 dias) e estado de envio de threads longas.
  - Orquestração estrita das 8 etapas do pipeline (§7 do README), garantindo que contas excluídas nunca disparam `GET /accounts/:id/statuses` e boosts de autores excluídos são descartados.
  - `MockSummarizationEngine` + resumo map-reduce para clusters grandes + validação de saída.
  - Tela **Digest** com progresso em tempo real, cancelamento, retomada parcial, aviso de IA e navegação para a thread original.
- **Verificação:** teste de integração com stub HTTP provando que contas com opt-out jamais são consultadas nem chegam ao `SummarizationEngine`.

### Fase 5 — Motor `llama.cpp` + Qwen & `ModelStore`
- **Entregáveis:**
  - Build nativo da biblioteca `libsilvertape_llm` a partir de commit pinado do `llama.cpp`, com estratégia de GPU por plataforma e fallback automático para CPU:
    - **Apple (iOS/iPadOS/macOS Apple Silicon):** backend **Metal** habilitado (memória unificada), com fallback para CPU em Macs Intel.
    - **Windows e Linux:** backend **Vulkan** (NVIDIA, AMD e Intel em um único binário), com fallback para CPU (`AVX2`/`NEON`).
    - **Android / ChromeOS:** Android NDK com alinhamento de página 16 KB, baseline confiável em **CPU Arm64 (`NEON`/`dotprod`/`i8mm`)** e aceleração **Vulkan** opcional condicionada a checagem de capacidade/estabilidade do driver, com fallback automático para CPU.
  - Binding `dart:ffi` executando em um **`Isolate` dedicado** (sem travar a UI).
  - Suporte a `Qwen3-1.7B` 4-bit GGUF (`/no_think` + remoção defensiva de `<think>…</think>`), `n_ctx = 4096`, `mmap`, descarregamento automático ao finalizar, em `onTrimMemory`/`didReceiveMemoryWarning` e ao ir para segundo plano.
  - `ModelStore` no app (fora de `summarization_kit`) com download HTTPS resumível (`Range`), aviso de tamanho e rede tarifada, verificação estrita de **SHA-256**, armazenamento fora de backup e opção de remover modelo em Ajustes.
  - Monitoramento térmico/bateria e `keepScreenOn` durante inferência no mobile.
- **Verificação:** execução real em iPhone 15 (6 GB), Android intermediário (6–8 GB) e desktop, medindo pico de memória (`< 2.5 GB` no mobile) e `tokens/s` em `docs/BENCHMARKS.md`.

### Fase 6 — Motores Locais do Sistema (`osLocal`) & `EngineSelector`
- **Entregáveis:**
  - Ponte Swift para **Apple Foundation Models** (iOS/iPadOS/macOS 26+) com `@Generable` e tratamento de `guardrailViolation` / `exceededContextWindowSize` / idioma não suportado.
  - Auditoria de termos e telemetria do **Google ML Kit GenAI / AICore (Gemini Nano)** (§3.2 e §9); se aprovado, ponte Kotlin via `MethodChannel`; caso contrário, registrar exceção em `docs/DECISIONS.md` e manter desabilitado.
  - `EngineSelector` automático com opção de forçar `llama.cpp` em Ajustes.
- **Verificação:** seleção automática em dispositivo compatível + fallback limpo para `llama.cpp` quando indisponível ou idioma não suportado.

### Fase 7 — Cliente Fediverse Completo
- **Entregáveis:**
  - **Thread View** (`/context`) com posts conectados, tratamento de posts apagados, enquetes, cartões de link e aviso de conteúdo (CW).
  - **Interações:** favoritar, impulsionar (com visibilidade), salvar, responder, seguir/deixar de seguir, silenciar, bloquear, bloquear domínio, denunciar.
  - **Compor:** texto, prévia e edição por parte na **thread longa**, retomada idempotente (`Idempotency-Key` persistido no SQLite), upload assíncrono de mídia (`POST /api/v2/media` + alt text), enquetes, agendamento e edição/exclusão de posts.
  - **Busca** (`/api/v2/search?resolve=true`), **Notificações** e **Perfis**.
- **Verificação:** testes de widget/integração cobrindo publicação de thread de 5.000 caracteres com interrupção e retomada sem duplicatas, e upload de mídia.

### Fase 8 — Polimento, Localização, Acessibilidade & Lançamento
- **Entregáveis:**
  - Localização completa (`en` e `pt-BR`) via ARB/`gen_l10n`.
  - Tela **Ajustes → Reconhecimentos** gerada/sincronizada com `THIRD_PARTY_NOTICES.md` e licença do modelo Qwen.
  - Auditoria de acessibilidade: `Semantics` (VoiceOver, TalkBack, leitores desktop), navegação por teclado, escala de fonte 200%, respeito a `disableAnimations`.
  - Auditoria de rede com proxy (mitmproxy) confirmando zero chamadas fora dos servidores do usuário e do host do modelo.
  - Checklists finais de App Store, Google Play e distribuição desktop.

---

## 5. Riscos Principais e Mitigações

| Risco | Impacto | Mitigação |
|---|---|---|
| Pico de RAM (`> 2.5 GB`) em celulares de 6 GB | Encerramento pelo OS (Jetsam / LMK) | `mmap`, `n_ctx = 4096`, `Isolate` único, descarregar modelo imediatamente após o digest e em avisos de memória; testar cedo na Fase 5 |
| Divergência de build nativo (`llama.cpp`) em 5 OSes | Atraso na integração | CMake unificado em `native/llama_cpp/`, commit pinado e CI testando compilação cruzada desde a Fase 5 |
| Termos ou telemetria do ML Kit GenAI incompatíveis com app pago/§9 | Bloqueio de loja/privacidade | Auditoria obrigatória antes da implementação; se falhar, `llama.cpp` já cobre 100% dos dispositivos Android |
| Qualidade/velocidade do `Qwen3-1.7B` Q4 em CPUs intermediárias | Digest lento (`> 6 min`) | Benchmark comparativo `Q4_K_M` vs `Q4_0` e alternativa `Qwen2.5-1.5B-Instruct` registrados em `docs/DECISIONS.md` |
