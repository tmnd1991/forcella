# Fork monitor: ragionamento sul design

Dec 31, 2026 · @Murgia Antonio

## L’idea in un colpo d’occhio

Un solo repository contiene configurazione, programma, dati e dashboard. GitHub Actions lo esegue una volta al giorno o a mano.

```mermaid
flowchart LR
  T(["cron giornaliero o avvio manuale"]) --> P
  subgraph REPO["il tuo repository"]
    C["config YAML"]
    P["programma Nim"]
    D[("data: snapshot JSON")]
  end
  C --> P
  U["repo upstream"] -->|git fetch| P
  F["tuoi fork"] -->|git fetch| P
  P --> D
  D --> R["render HTML"]
  R --> W["GitHub Pages"]
  W -->|link| G["commit originali"]
  W -->|copia| A["prompt per l'AI"]
```

Il programma non modifica mai i fork: osserva, racconta e prepara il lavoro per chi allinea.

## Il modello eseguibile

Il programma è un valore dichiarativo, letto da più interpreti. Seguiamo le tre regole della conversazione sugli executable models: il modello è dato puro, l’esecuzione lo legge, le viste ne derivano.

```mermaid
flowchart TB
  M["MODELLO: costanti Nim\npipeline, regole, stati, pagine, prompt"]
  M --> RUN["run: esegue"]
  M --> PLAN["plan: dice cosa farebbe"]
  M --> CHK["check: valida il modello"]
  M --> GR["graph: genera Mermaid"]
  M --> DOC["docs: genera tabelle e testo"]
  M --> TR["trace: cosa è successo in un run"]
  I["INVARIANTI\nscritti a parte"] -.verificano.-> M
  I -.verificano.-> RUN
  RUN --> L["FOGLIE: git, file, orologio, HTML"]
```

### La pipeline è un grafo di dati

Ogni passo dichiara ingressi, uscita e tipo di effetto. L’ordine di esecuzione si ricava dalle dipendenze, non è scritto a mano.

```mermaid
flowchart LR
  A["LoadConfig\nfile"] --> B["Validate\npuro"]
  B --> C["Fetch\ngit"]
  C --> D["ResolveBaseline\ngit"]
  D --> E["ListCommits\ngit"]
  E --> F["Classify\npuro"]
  F --> G["Snapshot\nfile"]
  G --> H["BuildPages\npuro"]
  H --> J["WriteSite\nfile"]
```

### Ogni repository ha il suo ciclo di vita

Il fallimento di un repository non ferma gli altri e diventa visibile nella sua pagina.

```mermaid
stateDiagram-v2
  [*] --> Pending
  Pending --> Fetched: fetch ok
  Fetched --> Compared: baseline trovata
  Compared --> Published: pagina generata
  Pending --> Failed: repo o branch assente
  Fetched --> Failed: baseline irraggiungibile
  Failed --> Published: pagina con il motivo
  Published --> [*]
```

### Cosa rende Nim adatto

| Idea | Meccanismo Nim | Cosa garantisce |
| --- | --- | --- |
| Il modello è dato | `const` di oggetti e varianti | Niente logica nascosta nel modello |
| Controlli prima di eseguire | blocco `static:` | Un grafo con cicli o buchi non compila |
| Parti pure davvero pure | `func` | Il compilatore rifiuta gli effetti collaterali |
| Nessuna foglia dimenticata | enum dei passi e `case` esaustivo | Un passo nuovo senza implementazione non compila |

Il vincolo che conta: nel modello non entrano funzioni anonime. Una condizione è un valore che si può stampare e disegnare. Se serve codice vero, ha un nome esplicito e il diagramma lo marca come «custom».

## Come si classifica un commit

Contare i commit per SHA non basta: un cherry-pick o un rebase porta la stessa modifica con uno SHA diverso, e risulterebbe «mancante» per sempre.

```mermaid
gitGraph
  commit id: "A"
  commit id: "B antenato"
  branch fork
  commit id: "F1 tua feature"
  commit id: "U1' cherry-pick"
  checkout main
  commit id: "U1 fix"
  commit id: "U2 novità"
```

Qui `main` è l’upstream. Al fork manca solo U2; all’upstream manca solo F1.

Le due direzioni usano la stessa regola, con sorgente e destinazione scambiate. La partenza è l’antenato comune, oppure il commit indicato in configurazione.

```mermaid
flowchart TD
  S(["commit della sorgente dopo la baseline"]) --> Q1{"già raggiungibile\ndalla destinazione?"}
  Q1 -->|sì| X["fuori dal diff"]
  Q1 -->|no| Q2{"ignorato o dichiarato\ngià portato nel YAML?"}
  Q2 -->|sì| I["Excluded, con motivo"]
  Q2 -->|no| Q3{"è un merge?"}
  Q3 -->|sì| MG["Merge"]
  Q3 -->|no| Q4{"stessa patch-id\nnella destinazione?"}
  Q4 -->|sì| EQ["Equivalent"]
  Q4 -->|no| MS["Missing"]
```

Nel programma questo diagramma è una tabella di decisione, e il diagramma viene generato da quella.

**Conseguenza:** conviene usare `git` e non solo l’API di confronto di GitHub. La patch-id richiede il contenuto delle modifiche, che un clone parziale scarica su richiesta.

**Limite:** uno squash di più commit sfugge alla patch-id. Per questo il YAML permette di dichiarare a mano che un commit è già stato portato.

## Esecuzione, storage, dashboard

Un solo workflow fa tutto: calcola, salva i dati e pubblica il sito.

```mermaid
sequenceDiagram
  participant T as cron o tu
  participant A as GitHub Actions
  participant G as repo su GitHub
  participant N as programma Nim
  participant P as Pages
  T->>A: avvio
  A->>G: checkout di config e dati
  A->>N: run
  loop ogni repository configurato
    N->>G: fetch di fork e upstream
    N->>N: classifica i commit
  end
  N-->>A: snapshot JSON e sito
  A->>G: commit dei dati
  A->>P: deploy del sito
```

I dati stanno in `data/`, un file per repository, con output deterministico. Così la storia Git mostra cosa è cambiato giorno per giorno. L’HTML non si committa: si rigenera e si pubblica.

```mermaid
flowchart TD
  H["index: tutti i repository\nstato, mancanti, ultimo run"] --> R["pagina repository"]
  H --> M["pagina modello\ndiagrammi generati"]
  R --> D1["manca al fork"]
  R --> D2["manca all'upstream"]
  D1 --> C1["commit con link"]
  D1 --> B1["bottone: prompt di allineamento"]
  D2 --> C2["commit con link"]
  D2 --> B2["bottone: prompt di contributo"]
```

Sui costi: per i repository pubblici Actions è [gratuito sui runner standard](https://docs.github.com/en/actions/reference/usage-limits-billing-and-administration).

**Attenzione:** nei repository pubblici GitHub [disattiva i workflow pianificati dopo 60 giorni](https://docs.github.com/en/enterprise-server@3.5/actions/learn-github-actions/usage-limits-billing-and-administration) senza attività. Un commit a ogni run dovrebbe evitarlo, ma va verificato che quello del bot conti. L’index deve comunque mostrare in evidenza la data dell’ultimo run.

## Configurazione e prompt per l’AI

Il YAML dice cosa osservare, il modello dice come. Proposta di forma:

```mermaid
classDiagram
  class Config {
    version
    defaults
  }
  class Watch {
    id
    fork
    upstream
    forkBranch
    upstreamBranch
  }
  class Baseline {
    forkSideFrom opzionale
    upstreamSideFrom opzionale
  }
  class Override {
    commit
    azione ignora o portato
    motivo
  }
  Config "1" --> "1..*" Watch
  Watch "1" --> "0..1" Baseline
  Watch "1" --> "0..*" Override
```

Anche il prompt è un dato: una lista di sezioni, diversa per direzione. Viene composto durante il build, e il bottone lo copia negli appunti senza bisogno di server.

```mermaid
flowchart LR
  S["snapshot del diff"] --> C{"direzione"}
  T["modello del prompt"] --> C
  C -->|upstream verso fork| P1["contesto: repo, branch, baseline\ncommit: SHA e link\nobiettivo: integrare senza perdere le modifiche locali\nvincoli: branch nuovo, niente force push\nfatto quando: test verdi e PR aperta"]
  C -->|fork verso upstream| P2["contesto: repo, branch, baseline\ncommit: SHA e link\nobiettivo: proporre modifiche pulite all'upstream\nvincoli: PR piccole, convenzioni del progetto\nfatto quando: bozze di PR da rivedere"]
```

⚠️ I messaggi di commit dell’upstream sono testo scritto da altri e finirebbero nel prompt di un agente. Vanno racchiusi e dichiarati come dati, non come istruzioni. Questo riduce il rischio ma non lo elimina: l’agente deve lavorare con permessi limitati e passare da una PR.

Per i diff molto grandi il prompt indica l’intervallo e il comando per elencarlo, invece di incollare centinaia di commit.

## Invarianti, rischi e decisioni aperte

Se il modello è il programma, serve una seconda affermazione indipendente che dica cosa deve sempre valere:

1. Ogni commit nell’intervallo ha esattamente uno stato: nessuno sparisce in silenzio.
2. Un commit «Missing» non è raggiungibile dalla destinazione.
3. Ogni repository configurato ha una pagina, anche se il run è fallito.
4. Stessi input producono gli stessi byte.
5. Un prompt cita solo commit del proprio diff.

| Rischio | Cosa succede | Risposta proposta |
| --- | --- | --- |
| Force push sull’upstream | La baseline configurata sparisce | Stato `Failed` con il motivo, nessun ripiego silenzioso |
| Squash upstream della tua PR | Commit segnati ancora mancanti | Dichiarazione manuale nel YAML |
| Repository enormi (Spark, Hadoop, Iceberg) | Run lenti | Clone parziale, cache, un job per repository |
| Workflow disattivato | Dati vecchi che sembrano attuali | Data dell’ultimo run in evidenza |

### Da decidere insieme

- [ ] Dati su `main` o su un branch separato? Propongo un branch `data`, per non sporcare la storia del codice.
- [ ] Lista esplicita o scoperta automatica dei fork? Propongo lista esplicita.
- [ ] Un branch per repository o più d’uno? Propongo di ammetterne più d’uno, come voci distinte.
- [ ] La dashboard pubblica va bene? Mostrerebbe quali fork segui e cosa non hai ancora contribuito.

**Primo passo consigliato:** un solo fork, solo la direzione «manca al fork», con il modello e il generatore Mermaid fin dall’inizio.
