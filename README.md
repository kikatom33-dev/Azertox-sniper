# Base distante des énigmes

## 1. Créer le dépôt public

Sur GitHub, créer un dépôt public vide nommé par exemple `sab-riddle-db`.
Ne pas ajouter automatiquement de README, `.gitignore` ou licence : les fichiers
du dossier courant seront le premier commit.

Dans PowerShell, depuis ce dossier :

```powershell
$User = "<GITHUB_USER>"
$Repo = "sab-riddle-db"

git init
git branch -M main
git remote add origin "https://github.com/$User/$Repo.git"
```

Le dépôt doit contenir au minimum :

```text
db.json
questions.csv
build.js
RiddleNormalizer.lua
RiddleDbLoader.lua
Azertox_Redeemer.lua
main.lua
.github/workflows/build.yml
```

## 2. Compiler la base

Le CSV d’entrée est strictement : `question,reponse,score,tags`.
Les tags multiples sont séparés par `|` ou `;`.

```powershell
node build.js questions.csv --output db.json --version 1
node build.js questions.csv --output db.json --check
```

Le compilateur :

- normalise les questions avec le même contrat que `RiddleNormalizer.lua` ;
- fusionne les questions identiques ;
- conserve les réponses dans l’ordre du CSV ;
- garde le score le plus élevé ;
- trie les clés et les tags ;
- calcule SHA-256 sur `entries` en JSON compact canonique ;
- vérifie `version`, `count`, les entrées et le checksum avant d’écrire.

Une nouvelle version locale s’incrémente automatiquement si `--version` est omis :

```powershell
node build.js questions.csv --output db.json
```

## 3. Premier commit, tag `v1`, publication

```powershell
git add db.json questions.csv build.js RiddleNormalizer.lua RiddleDbLoader.lua .github/workflows/build.yml README.md
git commit -m "build initial riddle database"
git push -u origin main
git tag -a v1 -m "Initial riddle database"
git push origin v1
```

L’URL CDN principale devient :

```text
https://cdn.jsdelivr.net/gh/<GITHUB_USER>/sab-riddle-db@main/db.json
```

Le miroir suit exactement la même arborescence dans un second dépôt public, par
exemple `sab-riddle-db-mirror` :

```text
https://cdn.jsdelivr.net/gh/<GITHUB_USER>/sab-riddle-db-mirror@main/db.json
```

## 4. Utiliser le chargeur Luau

Les deux ModuleScripts doivent être voisins. Le premier chargement se fait au boot,
puis un bouton peut appeler `reload()` manuellement :

```lua
local Loader = require(script.Parent.RiddleDbLoader)

local riddles = Loader.new({
    user = "<GITHUB_USER>",
    repo = "sab-riddle-db",
    mirrorUser = "<GITHUB_USER>",
    mirrorRepo = "sab-riddle-db-mirror",
    cachePath = "sab_riddle_db.json",
    -- geminiApiKey = cle_lue_depuis_la_configuration_locale,
})

riddles:boot()

local answer, result = riddles:resolve(questionText)
if answer then
    print(answer, result.source, result.score)
end

-- À appeler uniquement depuis le bouton de rechargement manuel.
-- riddles:reload()
```

Ne jamais committer la clé Gemini. La fournir depuis la configuration locale de
l’exécuteur, ou laisser `geminiApiKey` absent : le lookup local continue de
fonctionner et le dernier recours IA est simplement désactivé.

## 5. Lancer depuis Roblox

Le compte visible dans le Codespace est `kikatom33-dev` et le dépôt affiché est
`Azertox-sniper`. Après le commit et le push, exécuter cette seule ligne dans
l’exécuteur Luau :

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/kikatom33-dev/Azertox-sniper/main/main.lua"))()
```

Le lanceur expose ensuite :

```lua
local answer, meta = getgenv().AzertoxResolveRiddle(questionText)
```

`main.lua` charge le GUI, le redeemer, la base distante, le cache et le corpus
local. Le lookup GitHub passe avant le corpus compilé dans `Azertox_Redeemer.lua`.
Le script expose aussi `AzertoxResolveRiddle(questionText)` pour les intégrations.

Le bouton de rechargement manuel peut appeler :

```lua
getgenv().AzertoxReloadRiddleDB()
```

## 6. Mettre à jour la base

Modifier `questions.csv`, puis compiler et vérifier :

```powershell
node build.js questions.csv --output db.json
node build.js questions.csv --output db.json --check
git add questions.csv db.json
git commit -m "add riddle answers"
git push origin main
```

Le workflow GitHub bloque le push logique si le CSV et `db.json` divergent ou si
le checksum est faux. Après propagation, purger le fichier CDN :

```powershell
$User = "<GITHUB_USER>"
$Repo = "sab-riddle-db"
Invoke-WebRequest -Method Get -Uri "https://purge.jsdelivr.net/gh/$User/$Repo@main/db.json"
```

Vérifier ensuite le contenu distribué :

```powershell
Invoke-WebRequest -Uri "https://cdn.jsdelivr.net/gh/$User/$Repo@main/db.json" | Select-Object -ExpandProperty Content
```

## 7. Règles de contribution

1. Une ligne CSV par réponse valide.
2. Réponses multiples : répéter la question ; le compilateur fusionne et conserve l’ordre.
3. `score = 3` uniquement pour un fait vérifié, `2` pour une réponse fortement étayée,
   `1` pour une déduction.
4. Les questions restent en anglais si les énigmes du jeu le sont ; la normalisation
   s’occupe des alias et des variantes.
5. Toute modification passe par `node build.js questions.csv --output db.json --check`.
6. Les changements de contenu incrémentent `version` ; les changements incompatibles
   de schéma utilisent une version majeure et une note dans le commit.
7. Ne jamais ajouter de clé API, cookie, token ou donnée personnelle au dépôt.

## 8. Versionnement du fichier

Le champ `version` est un entier monotone dans `db.json`.

- ajout ou correction de réponses : incrément mineur local (`2`, `3`, etc.) ;
- changement de forme JSON ou de normalisation : documenter une migration et publier
  une nouvelle série majeure (`100`, `200`, etc.) si le chargeur doit distinguer les
  contrats ;
- le tag Git `v1`, `v2`, etc. marque les jalons humains, tandis que `version` sert au
  chargeur et au cache.
