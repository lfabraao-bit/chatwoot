# NexusZap — notas de versão

## Base atual: `v4.20.3-fazer-ai.158`

**Atualizado em:** 9 de dezembro de 2026  
**Branch de validação:** `jarvis/update-v4.20.3-fazer-ai.158`

Esta branch atualiza o fork NexusZap para a base Fazer `v4.20.3-fazer-ai.158`, que incorpora o Chatwoot `v4.20.3`.

### Alterações NexusZap preservadas

1. **Notificações iOS VoIP**
   - Corrige o registro de `apns_voip` no app móvel.
   - O identificador passa a usar `voip:<device_id>`, evitando o erro `Identifier can't be blank`.

2. **Build compatível com EasyPanel**
   - O Dockerfile não falha quando o contexto de build não inclui a pasta `.git`.
   - A etapa final também remove `.gitignore` somente se ele existir.

### Arquivos alterados

- `app/builders/notification_subscription_builder.rb`
  - Adiciona um identificador exclusivo para notificações `apns_voip`: `voip:<device_id>`.
  - Mantém a inscrição VoIP separada da inscrição FCM do mesmo iPhone e elimina a rejeição por identificador vazio.

- `docker/Dockerfile`
  - Troca a obtenção obrigatória do hash Git por uma operação tolerante à ausência de `.git`, gravando `unknown` quando necessário.
  - Troca `rm .gitignore` por `rm -f .gitignore`, evitando falha se o arquivo não vier no contexto de build do EasyPanel.

- `NEXUSZAP_RELEASE_NOTES.md`
  - Registra a base usada, o escopo dos patches próprios, os arquivos modificados e o procedimento de promoção.

- `public/brand-assets/nexuszap-logo.png`
  - Logo principal NexusZap para a tela de login e o painel em tema claro.

- `public/brand-assets/nexuszap-logo-dark.png`
  - Logo NexusZap para tema escuro.

- `public/brand-assets/nexuszap-logo-thumbnail.png`
  - Ícone quadrado NexusZap para favicon e PWA.

Após o deploy, use estes caminhos na página de marca:

```text
/brand-assets/nexuszap-logo.png
/brand-assets/nexuszap-logo-dark.png
/brand-assets/nexuszap-logo-thumbnail.png
```

### Navegação compacta NexusZap

Defina `NEXUSZAP_COMPACT_NAV=true` no ambiente do Chatwoot para reduzir a barra lateral a Conversas, Contatos, Relatórios e Configurações. O modo compacto preserva os atalhos essenciais dentro de cada grupo e apenas simplifica a interface; permissões e URLs diretas continuam sob as regras normais do Chatwoot.

### Escopo e implantação

- Esta branch é apenas de atualização e validação; ela **não aciona deploy automaticamente**.
- Antes de promovê-la para a branch usada pelo EasyPanel, validar build, migrations, backup e rollback em ambiente controlado.
- Os serviços `chatwoot` e `chatwoot-sidekiq` devem sempre usar a mesma revisão da imagem.

### Referências

- Base Fazer: `v4.20.3-fazer-ai.158`
- Patch inicial de VoIP: `aa03a7c`
- Correção de build EasyPanel: `a5b483a`
