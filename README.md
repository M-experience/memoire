# Memoire - V1

Application de suivi du mémoire de M2 : état de l'art (HAL, Cairn, OpenEdition, OpenAlex, tri par Claude), statuts de lecture, plan, versions de la problématique, jalons et commentaires des enseignants.

Memoire est développé par le **Lab-EDM**, laboratoire de l'École du Design des Mutations.

## Contenu
- `app/index.html` et `app/config.js` : le site (fichiers statiques, à déposer sur ricod.net).
- `supabase/migrations/001_init.sql` : base, fonctions d'accès, règles RLS, vue de synthèse.
- `supabase/functions/claude/index.ts` : fonction serveur qui appelle l'API Claude (clé cachée, budget annuel par utilisateur, journal des coûts).

## Rôles
- Étudiant EDM : connexion Google, adresses @ecole-edm.fr activées automatiquement.
- Autres adresses (étudiants, enseignants) : sur invitation de l'administrateur, puis compte avec mot de passe ou lien de connexion.
- Enseignant : ne voit que les étudiants qui lui sont attribués (un étudiant peut en avoir plusieurs).
- Admin : accès général (attributions, invitations, rôles, budgets IA).

## Mise en service
1. Créer le projet Supabase « memoire » (organisation EDM, région Paris).
2. Appliquer `001_init.sql`, déployer la fonction `claude`, saisir le secret `ANTHROPIC_API_KEY`.
3. Authentication : activer Google (identifiant OAuth « Interne » créé dans Google Cloud avec contact@ecole-edm.fr), renseigner l'adresse du site et les adresses de redirection.
4. Remplir `config.js` (adresse du projet et clé publique), déposer `app/` sur ricod.net.
5. Se connecter une première fois, puis passer son compte en admin.
