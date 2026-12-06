# Azertox-sniper — base distante des énigmes

Ce dossier est prêt à être copié à la racine du dépôt GitHub
`kikatom33-dev/Azertox-sniper`. Le corpus exporté contient 13 964 lignes source
et 12 187 questions normalisées dans `db.json`. Le gros corpus n’est plus
embarqué dans le redeemer : GitHub est la source principale, le cache local est
le chemin rapide, et le script ne garde qu’un petit filet de secours.

## 1. Créer le dépôt public

Le Codespace montré est déjà rattaché à `kikatom33-dev/Azertox-sniper`. Copie le
contenu de ce dossier dans la racine du dépôt, au même niveau que `.github` et
`main.lua` — pas dans un sous-dossier `sab-riddle-db`.

Dans PowerShell, depuis ce dossier :

```powershell
git status
node build.js questions.csv --output db.json --check
```

Le dépôt doit contenir au minimum :

```text
    db.json                 # 12 187 entrées normalisées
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
node build.js questions.csv --output db.json --version 2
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
git add .
git commit -m "publish remote riddle database and loader"
git push -u origin main
git tag -a v1 -m "Initial riddle database"
git push origin v1
```

L’URL CDN principale devient :

```text
https://cdn.jsdelivr.net/gh/kikatom33-dev/Azertox-sniper@main/db.json
```

Le repli automatique utilise aussi le fichier brut GitHub :

```text
https://raw.githubusercontent.com/kikatom33-dev/Azertox-sniper/main/db.json
```

## 4. Utiliser le chargeur Luau

Les deux ModuleScripts doivent être voisins. Le premier chargement se fait au boot,
puis un bouton peut appeler `reload()` manuellement :

```lua
local Loader = require(script.Parent.RiddleDbLoader)

local riddles = Loader.new({
    primaryUrl = "https://cdn.jsdelivr.net/gh/kikatom33-dev/Azertox-sniper@main/db.json",
    mirrorUrl = "https://raw.githubusercontent.com/kikatom33-dev/Azertox-sniper/main/db.json",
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
loadstring(game:HttpGet("https://raw.githubusercontent.com/kikatom33-dev/Azertox-sniper/main/main.lua?v=context-hotpath-remote-inspect-5"))()
```

Le lanceur expose ensuite :

```lua
local answer, meta = getgenv().AzertoxResolveRiddle(questionText)
```

`main.lua` charge le GUI, le redeemer, la base distante et le cache. Au premier
lancement sans cache, il télécharge `db.json`; ensuite le cache vérifié est
utilisé immédiatement. Le bouton de rechargement est le seul rafraîchissement
automatique après cette première installation. Le GUI et l’extension sont
compilés séparément pour éviter la limite Luau de 200 registres locaux. Le
lookup GitHub passe avant le petit corpus de secours.

Le mode rapide démarre avec `submitAfter = 1`, comme les snipers qui soumettent
un code dès son premier token. Un code annoncé sur plusieurs mots est concaténé
avant le clic. Le callback `CodesController` est appelé directement quand il est
identifiable; sinon le signal actif du bouton est sondé une seule fois puis réutilisé;
la copie presse-papiers est asynchrone et ne retarde pas la soumission. La version
affichée dans Settings est `Azertox 3.3.0`.

Le script garde aussi les 60 dernières annonces pendant cinq minutes. Une phrase
comme `I'm at the airport` peut donc résoudre immédiatement `where I am`. Les
brainrots présents dans `ReplicatedStorage.Datas.Animals` sont relus à chaud;
leurs revenus et raretés peuvent être utilisés sans republier `db.json`. Pour
forcer cette lecture manuellement :

```lua
getgenv().__AzertoxReloadLiveBrainrots()
```

Test sans envoyer de code au jeu :

```lua
getgenv().AzertoxUI.simulate("I AM ON MY LAPTOP RN")
local result = getgenv().__AzertoxContextLookup("IM PLAIN ON WHAT NOW")
print(result and result.answer, result and result.rule)
```

Le résultat attendu est `laptop` et `recent-context-device`.

Les FPS sont comptés sur le temps réel écoulé, et le ping est échantillonné puis
pris en médiane afin d’éviter une valeur optimiste ou une pointe isolée.
Le script expose aussi `AzertoxResolveRiddle(questionText)` pour les intégrations.

Le bouton de rechargement manuel peut appeler :

```lua
getgenv().AzertoxReloadRiddleDB()
```

Pour inspecter les remotes réellement présents dans la session, sans les
appeler :

```lua
getgenv().__AzertoxListCodeRemotes()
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
