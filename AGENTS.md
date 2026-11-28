# Guia obrigatório para agentes
**Modo autônomo:** ao receber a missão de RUN_PROJECT.md, execute todo o backlog em sequência, sem pedir confirmação entre itens. B01 não é ponto de parada. Retome sempre do último checkpoint. As regras de segurança permanecem aplicáveis.

Objetivo: entregar o backend demonstrativo descrito em ARCHITECTURE.md, com simplicidade de negócio e maturidade de engenharia. DECISIONS.md prevalece sobre inferências da PoC. Não mudar arquitetura aprovada, adicionar frontend, tecnologia, novas regras de negócio ou infraestrutura sem autorização.

## Fluxo por tarefa
1. Leia BACKLOG.md e PROGRESS.md; identifique um item e seus critérios. Carregue só a seção relevante da arquitetura e contrato.
2. Classifique risco, complexidade e custo. Use agente econômico para pesquisa/ajustes simples; padrão intermediário para código e testes; avançado para segurança, concorrência, transações, mensageria, arquitetura e incidentes difíceis. Máximo só se justificado. Configuração de modelos deve ser suportada pelo Codex instalado.
3. Trabalhe em branch por tarefa; TDD Red (comprovar falha correta), Green, Refactor, Validate. Para documentação/infra, use validações apropriadas, sem fabricar testes Red.
4. Execute verificações determinísticas (build, lint, testes, contratos, gates). Nunca afirmar sucesso sem evidência. Não desabilitar testes, relaxar regras ou esconder falhas.
5. Faça revisão proporcional ao risco e mantenha diff mínimo. Em caso de falha repetida, diagnostique causa; proponha escalonamento após duas tentativas com evidências, como limite inicial ajustável. Pare e registre impedimento se não houver progresso.
6. Registre em PROGRESS.md arquivos alterados, comandos executados, resultados, riscos e próximo passo. Prepare PR associado à Issue. Main protegida, CI obrigatório, deploy automático pós-merge conforme configuração aprovada.

## Segurança
Sem credenciais reais, PDFs reais, dados pessoais ou logs sensíveis; não versionar .env, dumps, terraform state, credenciais nem resultados de build. Use placeholders e documentação de configuração. Só provisionar recursos AWS da PoC no alvo autorizado e após checar identidade, região, plano e custos; nunca destruir, substituir recursos existentes ou ampliar permissões sem autorização. Não invocar serviços pagos fora do escopo. Não criar um ambiente por tarefa.
## Contexto
Leia primeiro este arquivo, BACKLOG/PROGRESS e os trechos relevantes; use rg e leitura direcionada. Resuma saídas longas e preserve evidência em artefatos/logs de teste, não em prompts gigantes. Handoff curto com hipóteses, arquivos, comandos, resultados e pendências. Não depender da memória da conversa.
