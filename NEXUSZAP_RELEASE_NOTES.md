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

### Escopo e implantação

- Esta branch é apenas de atualização e validação; ela **não aciona deploy automaticamente**.
- Antes de promovê-la para a branch usada pelo EasyPanel, validar build, migrations, backup e rollback em ambiente controlado.
- Os serviços `chatwoot` e `chatwoot-sidekiq` devem sempre usar a mesma revisão da imagem.

### Referências

- Base Fazer: `v4.20.3-fazer-ai.158`
- Patch inicial de VoIP: `aa03a7c`
- Correção de build EasyPanel: `a5b483a`
