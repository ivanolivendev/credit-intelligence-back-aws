# Regra financeira mínima sintética

Todos os valores do fixture são sintéticos, mensais, em moeda decimal e sem identificação pessoal.

- `disposableIncome = monthlyIncome - monthlyExpenses - monthlyObligations`
- `capacity = disposableIncome - requestedInstallment`
- `debtToIncomeRatio = (monthlyObligations + requestedInstallment) / monthlyIncome`, ou `0` se a renda for zero.

O Credit Core calcula e persiste esses valores usando decimal exato. A regra não aprova nem rejeita: a decisão permanece humana, após o dossiê estar completo. A IA somente explica os valores calculados.
