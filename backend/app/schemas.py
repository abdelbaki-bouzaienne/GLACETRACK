from __future__ import annotations

from datetime import date, datetime
from typing import Any
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field


class OrmModel(BaseModel):
    model_config = ConfigDict(from_attributes=True)


# ---- Auth ----
class LoginRequest(BaseModel):
    identifiant: str
    mot_de_passe: str


class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    utilisateur: "UtilisateurOut"


class UtilisateurOut(OrmModel):
    id: UUID
    identifiant: str
    nom_complet: str
    email: str | None = None
    telephone: str | None = None
    profil: str
    revendeur_gros_id: UUID | None = None
    revendeur_detaille_id: UUID | None = None
    actif: bool = True
    email_digests_actifs: bool = True
    email_format: str = "html"
    email_prefs: dict[str, bool] = Field(default_factory=dict)


class UtilisateurCreate(BaseModel):
    identifiant: str
    nom_complet: str
    profil: str
    mot_de_passe: str
    email: str | None = None
    telephone: str | None = None
    revendeur_gros_id: UUID | None = None
    revendeur_detaille_id: UUID | None = None


class UtilisateurUpdate(BaseModel):
    nom_complet: str | None = None
    email: str | None = None
    telephone: str | None = None
    profil: str | None = None
    actif: bool | None = None
    mot_de_passe: str | None = None
    revendeur_gros_id: UUID | None = None
    revendeur_detaille_id: UUID | None = None
    email_digests_actifs: bool | None = None
    email_format: str | None = None
    email_prefs: dict[str, bool] | None = None


# ---- Référentiels ----
class ZoneOut(OrmModel):
    id: UUID
    code: str
    nom: str
    description: str | None = None
    actif: bool = True
    revendeur_gros_id: UUID | None = None
    revendeur_gros_code: str | None = None
    revendeur_gros_nom: str | None = None


class ZoneCreate(BaseModel):
    code: str
    nom: str
    description: str | None = None
    revendeur_gros_id: UUID | None = None
    motif: str | None = None


class ZoneUpdate(BaseModel):
    nom: str | None = None
    description: str | None = None
    actif: bool | None = None
    # Réaffecte ces villes vers la zone (via affectation_ville_zone)
    ville_ids: list[UUID] | None = None
    # Réaffecte toutes les villes de ces gouvernorats vers la zone
    gouvernorat_ids: list[UUID] | None = None
    # Change le revendeur gros courant de la zone
    revendeur_gros_id: UUID | None = None
    motif: str | None = None


class VilleOut(OrmModel):
    id: UUID
    code: str
    nom: str
    delegation_id: UUID
    zone_id: UUID | None = None


class VilleCreate(BaseModel):
    code: str
    nom: str
    delegation_id: UUID
    zone_id: UUID
    date_debut: date | None = None
    motif: str = "Création via API"


class VilleUpdate(BaseModel):
    code: str | None = None
    nom: str | None = None
    delegation_id: UUID | None = None
    zone_id: UUID | None = None
    motif: str | None = None


class GouvernoratOut(OrmModel):
    id: UUID
    code: str
    nom: str


class GouvernoratCreate(BaseModel):
    code: str
    nom: str


class GouvernoratUpdate(BaseModel):
    code: str | None = None
    nom: str | None = None


class DelegationOut(OrmModel):
    id: UUID
    code: str
    nom: str
    gouvernorat_id: UUID


class DelegationCreate(BaseModel):
    code: str
    nom: str
    gouvernorat_id: UUID


class DelegationUpdate(BaseModel):
    code: str | None = None
    nom: str | None = None
    gouvernorat_id: UUID | None = None


class TnGeoSyncRequest(BaseModel):
    """Synchronise tn_geo → tables métier (gouvernorats / délégations / imadas→villes)."""

    scope: str  # gouvernorats | delegations | imadas
    zone_id: UUID | None = None
    date_debut: date | None = None
    motif: str = "Sync tn_geo via admin"


class RevendeurGrosOut(OrmModel):
    id: UUID
    code: str
    raison_sociale: str
    matricule_fiscal: str | None = None
    adresse: str | None = None
    telephone: str | None = None
    email: str | None = None
    actif: bool = True
    nb_clients: int = 0
    nb_pdv: int = 0
    nb_frigos: int = 0
    volume_total_litres: int = 0


class RevendeurGrosCreate(BaseModel):
    code: str
    raison_sociale: str
    matricule_fiscal: str | None = None
    adresse: str | None = None
    telephone: str | None = None
    email: str | None = None


class RevendeurGrosUpdate(BaseModel):
    raison_sociale: str | None = None
    matricule_fiscal: str | None = None
    adresse: str | None = None
    telephone: str | None = None
    email: str | None = None
    actif: bool | None = None


class GrosArbreFrigo(OrmModel):
    id: UUID
    numero_serie: str
    etat: str
    volume_litres: int | None = None


class GrosArbrePdv(OrmModel):
    id: UUID
    code: str
    nom: str
    ville_id: UUID | None = None
    adresse: str | None = None
    ville_nom: str | None = None
    nb_frigos: int = 0
    volume_total_litres: int = 0
    frigos: list[GrosArbreFrigo] = []


class GrosArbreClient(OrmModel):
    id: UUID
    code: str
    raison_sociale: str
    actif: bool = True
    responsable: str | None = None
    telephone: str | None = None
    nb_pdv: int = 0
    nb_frigos: int = 0
    volume_total_litres: int = 0
    points_vente: list[GrosArbrePdv] = []


class GrosArbreNode(OrmModel):
    id: UUID
    code: str
    raison_sociale: str
    actif: bool = True
    nb_clients: int = 0
    nb_pdv: int = 0
    nb_frigos: int = 0
    volume_total_litres: int = 0
    clients: list[GrosArbreClient] = []


class ProfilUpdate(BaseModel):
    """Mise à jour du profil de l'utilisateur connecté."""

    nom_complet: str | None = None
    email: str | None = None
    telephone: str | None = None
    mot_de_passe: str | None = None
    mot_de_passe_actuel: str | None = None
    email_digests_actifs: bool | None = None
    email_format: str | None = None
    email_prefs: dict[str, bool] | None = None


class RevendeurDetailleOut(OrmModel):
    id: UUID
    code: str
    raison_sociale: str
    responsable: str | None = None
    adresse: str | None = None
    telephone: str | None = None
    email: str | None = None
    actif: bool = True
    revendeur_gros_id: UUID | None = None
    nb_pdv: int = 0
    nb_frigos: int = 0
    volume_total_litres: int = 0


class RevendeurDetailleCreate(BaseModel):
    code: str
    raison_sociale: str
    responsable: str | None = None
    adresse: str | None = None
    telephone: str | None = None
    email: str | None = None
    revendeur_gros_id: UUID | None = None


class RevendeurDetailleUpdate(BaseModel):
    raison_sociale: str | None = None
    responsable: str | None = None
    adresse: str | None = None
    telephone: str | None = None
    email: str | None = None
    actif: bool | None = None


class GeoPoint(BaseModel):
    lon: float
    lat: float


class PointVenteOut(OrmModel):
    id: UUID
    code: str
    nom: str
    type_point_vente: str
    adresse: str | None = None
    ville_id: UUID
    revendeur_detaille_id: UUID
    telephone: str | None = None
    email: str | None = None
    superficie: float | None = None
    contrat_numero: str | None = None
    contrat_date: date | None = None
    actif: bool = True
    position: GeoPoint | None = None
    updated_at: datetime | None = None
    version: int = 1
    nb_frigos: int = 0
    volume_total_litres: int = 0


class PointVenteCreate(BaseModel):
    code: str
    nom: str
    type_point_vente: str
    ville_id: UUID
    revendeur_detaille_id: UUID
    adresse: str | None = None
    telephone: str | None = None
    email: str | None = None
    superficie: float | None = None
    contrat_numero: str | None = None
    contrat_date: date | None = None
    position: GeoPoint | None = None
    id: UUID | None = None


class PointVenteUpdate(BaseModel):
    nom: str | None = None
    adresse: str | None = None
    telephone: str | None = None
    email: str | None = None
    superficie: float | None = None
    contrat_numero: str | None = None
    contrat_date: date | None = None
    position: GeoPoint | None = None
    actif: bool | None = None
    version: int


# ---- Parc ----
class ModeleRefrigerateurOut(OrmModel):
    id: UUID
    marque: str
    modele: str
    volume_litres: int
    volume_min_litres: int | None = None
    volume_max_litres: int | None = None
    catalogue: bool = True


class RefrigerateurOut(OrmModel):
    id: UUID
    numero_serie: str
    modele_id: UUID
    date_acquisition: date | None = None
    etat: str
    updated_at: datetime | None = None
    version: int = 1
    qr_payload: str | None = None
    revendeur_gros_id: UUID | None = None
    # Enrichissement filtre / affichage
    volume_litres: int | None = None
    marque: str | None = None
    modele: str | None = None
    zone_id: UUID | None = None
    ville_id: UUID | None = None
    delegation_id: UUID | None = None
    gouvernorat_id: UUID | None = None
    point_vente_id: UUID | None = None


class RefrigerateurCreate(BaseModel):
    numero_serie: str
    modele_id: UUID
    volume_litres: int | None = None
    date_acquisition: date | None = None
    etat: str = "FONCTIONNEL"
    id: UUID | None = None
    revendeur_gros_id: UUID | None = None


class RefrigerateurUpdate(BaseModel):
    etat: str | None = None
    date_acquisition: date | None = None
    modele_id: UUID | None = None
    volume_litres: int | None = None
    version: int


class AffectationOut(OrmModel):
    id: UUID
    refrigerateur_id: UUID
    point_vente_id: UUID
    periode_debut: date
    periode_fin: date | None = None
    updated_at: datetime | None = None
    version: int = 1
    confirme_le: datetime | None = None
    confirme_par: UUID | None = None
    execute_le: datetime | None = None
    execute_par: UUID | None = None


class AffectationCreate(BaseModel):
    refrigerateur_id: UUID
    point_vente_id: UUID
    date_debut: date | None = None
    id: UUID | None = None


class AffectationCloture(BaseModel):
    date_fin: date
    version: int


# ---- Visites / réclamations / interventions ----
class VisiteCreate(BaseModel):
    id: UUID | None = None
    affectation_id: UUID
    position: GeoPoint
    precision_gps_m: float | None = None
    date_visite: datetime
    commentaire: str | None = None


class VisiteOut(OrmModel):
    id: UUID
    affectation_id: UUID
    position: GeoPoint
    precision_gps_m: float | None = None
    date_visite: datetime
    recu_le: datetime
    utilisateur_id: UUID
    commentaire: str | None = None


class ReclamationCreate(BaseModel):
    id: UUID | None = None
    reference: str
    affectation_id: UUID
    description: str
    priorite: str = "NORMALE"
    client_cree_le: datetime | None = None


class ReclamationOut(OrmModel):
    id: UUID
    reference: str
    affectation_id: UUID
    declaree_par: UUID
    date_creation: datetime
    description: str
    priorite: str
    statut: str
    date_resolution: datetime | None = None
    updated_at: datetime | None = None
    version: int = 1
    nb_interventions: int = 0
    nb_interventions_ouvertes: int = 0
    peut_cloturer: bool = True
    confirmation_ok: bool | None = None
    confirmation_le: datetime | None = None
    confirmation_par: UUID | None = None


class ReclamationUpdate(BaseModel):
    statut: str | None = None
    priorite: str | None = None
    date_resolution: datetime | None = None
    version: int


class ReclamationValider(BaseModel):
    motif: str | None = None


class InterventionCreate(BaseModel):
    id: UUID | None = None
    reclamation_id: UUID | None = None
    affectation_id: UUID
    technicien_id: UUID
    type_intervention: str
    date_planifiee: date
    client_cree_le: datetime | None = None


class InterventionOut(OrmModel):
    id: UUID
    reclamation_id: UUID | None = None
    affectation_id: UUID
    technicien_id: UUID
    type_intervention: str
    date_planifiee: date
    date_realisation: datetime | None = None
    statut: str
    rapport: str | None = None
    diagnostic: str | None = None
    pieces_utilisees: str | None = None
    signe_par_nom: str | None = None
    signe_le: datetime | None = None
    updated_at: datetime | None = None
    version: int = 1


class InterventionUpdate(BaseModel):
    statut: str | None = None
    date_realisation: datetime | None = None
    rapport: str | None = None
    diagnostic: str | None = None
    pieces_utilisees: str | None = None
    signe_par_nom: str | None = None
    signe_le: datetime | None = None
    technicien_id: UUID | None = None
    type_intervention: str | None = None
    date_planifiee: date | None = None
    version: int


# ---- Audits ----
class ModeleAuditOut(OrmModel):
    id: UUID
    code: str
    nom: str
    description: str | None = None
    actif: bool = True


class CritereAuditOut(OrmModel):
    id: UUID
    modele_id: UUID
    code: str
    libelle: str
    ordre: int
    obligatoire: bool
    photo_requise: bool


class AuditCreate(BaseModel):
    id: UUID | None = None
    reference: str
    modele_id: UUID
    point_vente_id: UUID
    auditeur_id: UUID
    date_planifiee: date


class AuditOut(OrmModel):
    id: UUID
    reference: str
    modele_id: UUID
    point_vente_id: UUID
    auditeur_id: UUID
    date_planifiee: date
    date_realisation: datetime | None = None
    statut: str
    commentaire: str | None = None
    updated_at: datetime | None = None
    version: int = 1


class AuditUpdate(BaseModel):
    statut: str | None = None
    commentaire: str | None = None
    date_realisation: datetime | None = None
    date_planifiee: date | None = None
    auditeur_id: UUID | None = None
    point_vente_id: UUID | None = None
    version: int


class ResultatAuditCreate(BaseModel):
    id: UUID | None = None
    audit_id: UUID
    critere_id: UUID
    resultat: str
    gravite: str | None = None
    commentaire: str | None = None
    client_cree_le: datetime | None = None


class ResultatAuditOut(OrmModel):
    id: UUID
    audit_id: UUID
    modele_id: UUID
    critere_id: UUID
    resultat: str
    gravite: str | None = None
    commentaire: str | None = None
    updated_at: datetime | None = None
    version: int = 1


class ActionCorrectiveCreate(BaseModel):
    id: UUID | None = None
    resultat_id: UUID
    description: str
    responsable_id: UUID | None = None
    echeance: date
    client_cree_le: datetime | None = None


class ActionCorrectiveOut(OrmModel):
    id: UUID
    resultat_id: UUID
    description: str
    responsable_id: UUID | None = None
    echeance: date
    statut: str
    date_realisation: datetime | None = None
    verifiee_par: UUID | None = None
    commentaire: str | None = None
    updated_at: datetime | None = None
    version: int = 1


class ActionCorrectiveUpdate(BaseModel):
    statut: str | None = None
    date_realisation: datetime | None = None
    commentaire: str | None = None
    verifiee_par: UUID | None = None
    version: int


# ---- Documents / pièces jointes ----
class DocumentOut(OrmModel):
    id: UUID
    nom_fichier: str
    type_mime: str
    taille_octets: int | None = None
    chemin_stockage: str
    empreinte_sha256: str | None = None
    cree_le: datetime | None = None
    cree_par: UUID | None = None


class PieceJointeOut(OrmModel):
    id: UUID
    document_id: UUID
    categorie: str
    point_vente_id: UUID | None = None
    refrigerateur_id: UUID | None = None
    visite_id: UUID | None = None
    audit_id: UUID | None = None
    resultat_id: UUID | None = None
    action_corrective_id: UUID | None = None
    reclamation_id: UUID | None = None
    intervention_id: UUID | None = None
    contrat_id: UUID | None = None
    prise_le: datetime | None = None
    prise_par: UUID | None = None
    prise_par_nom: str | None = None
    updated_at: datetime | None = None
    version: int = 1
    nom_fichier: str | None = None
    type_mime: str | None = None
    taille_octets: int | None = None
    empreinte_sha256: str | None = None


class AuditComparaisonCritere(OrmModel):
    critere_id: UUID
    code: str
    libelle: str
    resultat_a: str | None = None
    gravite_a: str | None = None
    resultat_b: str | None = None
    gravite_b: str | None = None
    change: bool = False


class AuditComparaisonOut(OrmModel):
    audit_a_id: UUID
    audit_b_id: UUID
    reference_a: str
    reference_b: str
    date_a: date | None = None
    date_b: date | None = None
    criteres: list[AuditComparaisonCritere]


class HistoriqueReparationOut(OrmModel):
    kind: str  # INTERVENTION | RECLAMATION | VISITE
    id: UUID
    date_ref: date | datetime | None = None
    statut: str | None = None
    libelle: str
    detail: str | None = None
    reclamation_id: UUID | None = None
    intervention_id: UUID | None = None


# ---- Contrats ----
class ContratCreate(BaseModel):
    id: UUID | None = None
    reference: str
    type_contrat: str
    revendeur_gros_id: UUID | None = None
    revendeur_detaille_id: UUID | None = None
    date_signature: date | None = None
    date_fin: date | None = None
    statut: str = "BROUILLON"


class ContratUpdate(BaseModel):
    type_contrat: str | None = None
    date_signature: date | None = None
    date_fin: date | None = None
    statut: str | None = None
    version: int


class ContratOut(OrmModel):
    id: UUID
    reference: str
    type_contrat: str
    revendeur_gros_id: UUID | None = None
    revendeur_detaille_id: UUID | None = None
    date_signature: date | None = None
    date_fin: date | None = None
    statut: str
    document_id: UUID | None = None
    updated_at: datetime | None = None
    version: int = 1


class ContratSignatureCreate(BaseModel):
    partie: str
    signataire_nom: str
    fonction: str | None = None
    mode_signature: str = "PAPIER_SCANNE"
    signe_le: datetime | None = None


class ContratSignatureOut(OrmModel):
    id: UUID
    contrat_id: UUID
    partie: str
    signataire_nom: str
    fonction: str | None = None
    signe_le: datetime
    mode_signature: str
    document_id: UUID | None = None


# ---- Sync ----
class SyncPullRequest(BaseModel):
    since: datetime | None = None
    appareil_id: UUID | None = None


class SyncMutation(BaseModel):
    cle: UUID
    type: str
    payload: dict[str, Any]
    client_cree_le: datetime | None = None


class SyncPushRequest(BaseModel):
    appareil_id: UUID
    mutations: list[SyncMutation] = Field(default_factory=list)
    horloge_appareil: datetime | None = None
    version_appli: str | None = None


class SyncMutationResult(BaseModel):
    cle: UUID
    statut: str  # acceptee | deja_recue | conflit | rejetee
    detail: str | None = None
    resultat: dict[str, Any] | None = None


class SyncPushResponse(BaseModel):
    resultats: list[SyncMutationResult]
    serveur_maintenant: datetime


class SyncPullResponse(BaseModel):
    curseur: datetime
    tables: dict[str, list[dict[str, Any]]]


class AppareilCreate(BaseModel):
    code: str
    libelle: str | None = None
    plateforme: str
    version_appli: str | None = None


class AppareilOut(OrmModel):
    id: UUID
    code: str
    utilisateur_id: UUID
    libelle: str | None = None
    plateforme: str
    version_appli: str | None = None
    statut: str
    dernier_sync: datetime | None = None


# ---- Carte ----
class CarteFrigoOut(BaseModel):
    refrigerateur_id: UUID
    numero_serie: str
    etat: str
    marque: str | None = None
    modele: str | None = None
    volume_litres: int | None = None
    affectation_id: UUID | None = None


class CartePointOut(BaseModel):
    refrigerateur_id: UUID
    numero_serie: str
    etat: str
    point_vente_id: UUID
    point_vente_code: str
    point_vente_nom: str
    lon: float
    lat: float
    marque: str | None = None
    modele: str | None = None
    volume_litres: int | None = None
    zone_id: UUID | None = None
    zone_code: str | None = None
    zone_nom: str | None = None
    ville_id: UUID | None = None
    ville_nom: str | None = None
    revendeur_gros_id: UUID | None = None
    revendeur_gros_code: str | None = None
    revendeur_gros_nom: str | None = None
    revendeur_detaille_id: UUID | None = None
    revendeur_detaille_nom: str | None = None


class CartePointVenteOut(BaseModel):
    point_vente_id: UUID
    code: str
    nom: str
    type_point_vente: str | None = None
    adresse: str | None = None
    telephone: str | None = None
    responsable: str | None = None
    lon: float
    lat: float
    zone_id: UUID | None = None
    zone_code: str | None = None
    zone_nom: str | None = None
    ville_id: UUID | None = None
    ville_nom: str | None = None
    revendeur_gros_id: UUID | None = None
    revendeur_gros_code: str | None = None
    revendeur_gros_nom: str | None = None
    revendeur_detaille_id: UUID | None = None
    revendeur_detaille_nom: str | None = None
    nb_fonctionnel: int = 0
    nb_maintenance: int = 0
    nb_panne: int = 0
    nb_total: int = 0
    refrigerateurs: list[CarteFrigoOut] = []


class MessageOut(BaseModel):
    detail: str
