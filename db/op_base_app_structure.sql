SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: citext; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS citext WITH SCHEMA public;


--
-- Name: EXTENSION citext; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION citext IS 'data type for case-insensitive character strings';


--
-- Name: pgcrypto; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;


--
-- Name: EXTENSION pgcrypto; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION pgcrypto IS 'cryptographic functions';


--
-- Name: enforce_client_auth_email_otp_proof(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.enforce_client_auth_email_otp_proof() RETURNS trigger
    LANGUAGE plpgsql
    AS $$ BEGIN IF OLD.email_otp_context->>'verified_at' IS NOT NULL AND NEW.email_otp_context IS DISTINCT FROM OLD.email_otp_context THEN RAISE EXCEPTION 'committed email OTP proof is immutable'; END IF; RETURN NEW; END; $$;


--
-- Name: enforce_client_email_terminal_otp_facts(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.enforce_client_email_terminal_otp_facts() RETURNS trigger
    LANGUAGE plpgsql
    AS $$ BEGIN IF (OLD.otp_consumed_at IS NOT NULL OR OLD.otp_cancelled_at IS NOT NULL) AND ROW(NEW.purpose, NEW.otp_generation, NEW.otp_verifier, NEW.otp_expires_at, NEW.otp_consumed_at, NEW.otp_cancelled_at, NEW.otp_receipt_verifier, NEW.otp_result_expires_at, NEW.surface, NEW.transaction_id, NEW.actor_ref, NEW.session_ref, NEW.operation, NEW.expires_at, NEW.email_candidate_ref, NEW.normalized_email_digest, NEW.bootstrap_ceremony_transaction_ref) IS DISTINCT FROM ROW(OLD.purpose, OLD.otp_generation, OLD.otp_verifier, OLD.otp_expires_at, OLD.otp_consumed_at, OLD.otp_cancelled_at, OLD.otp_receipt_verifier, OLD.otp_result_expires_at, OLD.surface, OLD.transaction_id, OLD.actor_ref, OLD.session_ref, OLD.operation, OLD.expires_at, OLD.email_candidate_ref, OLD.normalized_email_digest, OLD.bootstrap_ceremony_transaction_ref) THEN RAISE EXCEPTION 'terminal OTP facts are immutable'; END IF; RETURN NEW; END; $$;


--
-- Name: enforce_client_telephone_terminal_otp_facts(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.enforce_client_telephone_terminal_otp_facts() RETURNS trigger
    LANGUAGE plpgsql
    AS $$ BEGIN IF (OLD.otp_consumed_at IS NOT NULL OR OLD.otp_cancelled_at IS NOT NULL) AND ROW(NEW.purpose, NEW.otp_generation, NEW.otp_verifier, NEW.otp_expires_at, NEW.otp_consumed_at, NEW.otp_cancelled_at, NEW.otp_receipt_verifier, NEW.otp_result_expires_at, NEW.surface, NEW.transaction_id, NEW.actor_ref, NEW.session_ref, NEW.operation, NEW.expires_at, NEW.telephone_candidate_ref, NEW.normalized_number_digest) IS DISTINCT FROM ROW(OLD.purpose, OLD.otp_generation, OLD.otp_verifier, OLD.otp_expires_at, OLD.otp_consumed_at, OLD.otp_cancelled_at, OLD.otp_receipt_verifier, OLD.otp_result_expires_at, OLD.surface, OLD.transaction_id, OLD.actor_ref, OLD.session_ref, OLD.operation, OLD.expires_at, OLD.telephone_candidate_ref, OLD.normalized_number_digest) THEN RAISE EXCEPTION 'terminal OTP facts are immutable'; END IF; RETURN NEW; END; $$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: ar_internal_metadata; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ar_internal_metadata (
    key character varying NOT NULL,
    value character varying,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.ar_internal_metadata ALTER COLUMN key SET (pg_attver=57263080);
ALTER TABLE ONLY public.ar_internal_metadata ALTER COLUMN value SET (pg_attver=57263080);
ALTER TABLE ONLY public.ar_internal_metadata ALTER COLUMN created_at SET (pg_attver=57263080);
ALTER TABLE ONLY public.ar_internal_metadata ALTER COLUMN updated_at SET (pg_attver=57263080);


--
-- Name: base_sign_in_activation_credentials; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.base_sign_in_activation_credentials (
    id bigint NOT NULL,
    activation_id bigint NOT NULL,
    grant_ref character varying(21) NOT NULL,
    encrypted_credentials text CONSTRAINT base_sign_in_activation_credenti_encrypted_credentials_not_null NOT NULL,
    expires_at timestamp with time zone NOT NULL
);
ALTER TABLE ONLY public.base_sign_in_activation_credentials ALTER COLUMN id SET (pg_attver=17394917016);
ALTER TABLE ONLY public.base_sign_in_activation_credentials ALTER COLUMN activation_id SET (pg_attver=17394917016);
ALTER TABLE ONLY public.base_sign_in_activation_credentials ALTER COLUMN grant_ref SET (pg_attver=17394917016);
ALTER TABLE ONLY public.base_sign_in_activation_credentials ALTER COLUMN encrypted_credentials SET (pg_attver=17394917016);
ALTER TABLE ONLY public.base_sign_in_activation_credentials ALTER COLUMN expires_at SET (pg_attver=17394917016);


--
-- Name: base_sign_in_activation_credentials_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.base_sign_in_activation_credentials_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: base_sign_in_activation_credentials_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.base_sign_in_activation_credentials_id_seq OWNED BY public.base_sign_in_activation_credentials.id;


--
-- Name: base_sign_in_activations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.base_sign_in_activations (
    id bigint NOT NULL,
    reservation_id bigint NOT NULL,
    completion_id character varying(21) NOT NULL,
    root_session_id bigint NOT NULL,
    activated_at timestamp with time zone NOT NULL
);
ALTER TABLE ONLY public.base_sign_in_activations ALTER COLUMN id SET (pg_attver=17191660160);
ALTER TABLE ONLY public.base_sign_in_activations ALTER COLUMN reservation_id SET (pg_attver=17191660160);
ALTER TABLE ONLY public.base_sign_in_activations ALTER COLUMN completion_id SET (pg_attver=17191660160);
ALTER TABLE ONLY public.base_sign_in_activations ALTER COLUMN root_session_id SET (pg_attver=17191660160);
ALTER TABLE ONLY public.base_sign_in_activations ALTER COLUMN activated_at SET (pg_attver=17191660160);


--
-- Name: base_sign_in_activations_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.base_sign_in_activations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: base_sign_in_activations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.base_sign_in_activations_id_seq OWNED BY public.base_sign_in_activations.id;


--
-- Name: base_sign_in_cookie_deliveries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.base_sign_in_cookie_deliveries (
    id bigint NOT NULL,
    activation_id bigint NOT NULL,
    locator_digest character varying(64) NOT NULL,
    deadline_at timestamp with time zone NOT NULL
);
ALTER TABLE ONLY public.base_sign_in_cookie_deliveries ALTER COLUMN id SET (pg_attver=17394952072);
ALTER TABLE ONLY public.base_sign_in_cookie_deliveries ALTER COLUMN activation_id SET (pg_attver=17394952072);
ALTER TABLE ONLY public.base_sign_in_cookie_deliveries ALTER COLUMN locator_digest SET (pg_attver=17394952072);
ALTER TABLE ONLY public.base_sign_in_cookie_deliveries ALTER COLUMN deadline_at SET (pg_attver=17394952072);


--
-- Name: base_sign_in_cookie_deliveries_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.base_sign_in_cookie_deliveries_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: base_sign_in_cookie_deliveries_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.base_sign_in_cookie_deliveries_id_seq OWNED BY public.base_sign_in_cookie_deliveries.id;


--
-- Name: base_sign_in_cookie_delivery_consumptions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.base_sign_in_cookie_delivery_consumptions (
    id bigint NOT NULL,
    delivery_id bigint NOT NULL,
    consumed_at timestamp with time zone NOT NULL
);
ALTER TABLE ONLY public.base_sign_in_cookie_delivery_consumptions ALTER COLUMN id SET (pg_attver=17394977144);
ALTER TABLE ONLY public.base_sign_in_cookie_delivery_consumptions ALTER COLUMN delivery_id SET (pg_attver=17394977144);
ALTER TABLE ONLY public.base_sign_in_cookie_delivery_consumptions ALTER COLUMN consumed_at SET (pg_attver=17394977144);


--
-- Name: base_sign_in_cookie_delivery_consumptions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.base_sign_in_cookie_delivery_consumptions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: base_sign_in_cookie_delivery_consumptions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.base_sign_in_cookie_delivery_consumptions_id_seq OWNED BY public.base_sign_in_cookie_delivery_consumptions.id;


--
-- Name: base_sign_in_prior_revocations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.base_sign_in_prior_revocations (
    id bigint NOT NULL,
    reservation_id bigint NOT NULL,
    prior_root_session_id bigint NOT NULL
);
ALTER TABLE ONLY public.base_sign_in_prior_revocations ALTER COLUMN id SET (pg_attver=17191695496);
ALTER TABLE ONLY public.base_sign_in_prior_revocations ALTER COLUMN reservation_id SET (pg_attver=17191695496);
ALTER TABLE ONLY public.base_sign_in_prior_revocations ALTER COLUMN prior_root_session_id SET (pg_attver=17191695496);


--
-- Name: base_sign_in_prior_revocations_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.base_sign_in_prior_revocations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: base_sign_in_prior_revocations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.base_sign_in_prior_revocations_id_seq OWNED BY public.base_sign_in_prior_revocations.id;


--
-- Name: base_sign_in_reservations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.base_sign_in_reservations (
    id bigint NOT NULL,
    public_id character varying(21) NOT NULL,
    authorization_transaction_id bigint NOT NULL,
    client_id character varying NOT NULL,
    subject_ref character varying(21) NOT NULL,
    browser_binding_digest character varying NOT NULL,
    sender_thumbprint character varying NOT NULL,
    authentication_evidence_id bigint NOT NULL,
    state character varying NOT NULL,
    deadline_at timestamp with time zone NOT NULL,
    revision integer DEFAULT 0 NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT base_sign_in_reservation_revision CHECK ((revision >= 0)),
    CONSTRAINT base_sign_in_reservation_state CHECK (((state)::text = ANY ((ARRAY['pending'::character varying, 'activated'::character varying, 'cancelled'::character varying, 'expired'::character varying])::text[])))
);
ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN id SET (pg_attver=17191607704);
ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN public_id SET (pg_attver=17191607704);
ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN authorization_transaction_id SET (pg_attver=17191607704);
ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN client_id SET (pg_attver=17191607704);
ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN subject_ref SET (pg_attver=17191607704);
ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN browser_binding_digest SET (pg_attver=17191607704);
ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN sender_thumbprint SET (pg_attver=17191607704);
ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN authentication_evidence_id SET (pg_attver=17191607704);
ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN state SET (pg_attver=17191607704);
ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN deadline_at SET (pg_attver=17191607704);
ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN revision SET (pg_attver=17191607704);
ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN created_at SET (pg_attver=17191607704);
ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN updated_at SET (pg_attver=17191607704);


--
-- Name: base_sign_in_reservations_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.base_sign_in_reservations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: base_sign_in_reservations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.base_sign_in_reservations_id_seq OWNED BY public.base_sign_in_reservations.id;


--
-- Name: client_auth_admission_binding_statuses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_auth_admission_binding_statuses (
    id bigint NOT NULL
);
ALTER TABLE ONLY public.client_auth_admission_binding_statuses ALTER COLUMN id SET (pg_attver=57277408);


--
-- Name: client_auth_admission_binding_statuses_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_auth_admission_binding_statuses_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_auth_admission_binding_statuses_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_auth_admission_binding_statuses_id_seq OWNED BY public.client_auth_admission_binding_statuses.id;


--
-- Name: client_auth_admission_bindings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_auth_admission_bindings (
    id bigint NOT NULL,
    entry_ref uuid NOT NULL,
    purpose character varying NOT NULL,
    authorization_transaction_id bigint,
    step_up_ceremony_transaction_id bigint,
    base_token_id bigint,
    base_browser_digest character varying(64) NOT NULL,
    auth_ceremony_session_id bigint,
    confirmation_ref uuid,
    base_confirmed_at timestamp with time zone,
    redeemed_at timestamp with time zone,
    admitted_auth_ceremony_session_id bigint,
    retired_at timestamp with time zone,
    expires_at timestamp with time zone NOT NULL,
    created_at timestamp with time zone NOT NULL,
    updated_at timestamp with time zone NOT NULL,
    entry_intent character varying NOT NULL,
    curfew_at timestamp(6) with time zone NOT NULL,
    status_id bigint DEFAULT 10 NOT NULL,
    CONSTRAINT client_admission_binding_entry_intent CHECK (((((purpose)::text = ANY (ARRAY[('authentication_handoff'::character varying)::text, ('invitation_handoff'::character varying)::text])) AND ((entry_intent)::text = ANY (ARRAY[('sign_in'::character varying)::text, ('sign_up'::character varying)::text]))) OR (((purpose)::text = ANY (ARRAY[('step_up_handoff'::character varying)::text, ('reauthentication_handoff'::character varying)::text, ('bootstrap_handoff'::character varying)::text, ('credential_registration_handoff'::character varying)::text, ('credential_change_handoff'::character varying)::text])) AND ((entry_intent)::text = 'not_applicable'::text)))),
    CONSTRAINT client_admission_binding_status_facts CHECK ((((status_id = 10) AND (auth_ceremony_session_id IS NULL) AND (confirmation_ref IS NULL) AND (base_confirmed_at IS NULL) AND (redeemed_at IS NULL) AND (admitted_auth_ceremony_session_id IS NULL) AND (retired_at IS NULL)) OR ((status_id = 20) AND (auth_ceremony_session_id IS NOT NULL) AND (confirmation_ref IS NOT NULL) AND (base_confirmed_at IS NULL) AND (redeemed_at IS NULL) AND (admitted_auth_ceremony_session_id IS NULL) AND (retired_at IS NULL)) OR ((status_id = 30) AND (auth_ceremony_session_id IS NOT NULL) AND (confirmation_ref IS NOT NULL) AND (base_confirmed_at IS NOT NULL) AND (redeemed_at IS NULL) AND (admitted_auth_ceremony_session_id IS NULL) AND (retired_at IS NULL)) OR ((status_id = 40) AND (auth_ceremony_session_id IS NOT NULL) AND (confirmation_ref IS NOT NULL) AND (base_confirmed_at IS NOT NULL) AND (redeemed_at IS NOT NULL) AND (admitted_auth_ceremony_session_id IS NOT NULL) AND (retired_at IS NULL)) OR ((status_id = 90) AND (redeemed_at IS NULL) AND (admitted_auth_ceremony_session_id IS NULL) AND (retired_at IS NOT NULL)) OR ((status_id = 91) AND (auth_ceremony_session_id IS NOT NULL) AND (confirmation_ref IS NOT NULL) AND (base_confirmed_at IS NOT NULL) AND (redeemed_at IS NOT NULL) AND (admitted_auth_ceremony_session_id IS NOT NULL) AND (retired_at IS NULL)))),
    CONSTRAINT client_admission_bindings_auth_proof_pair CHECK ((((auth_ceremony_session_id IS NULL) AND (confirmation_ref IS NULL)) OR ((auth_ceremony_session_id IS NOT NULL) AND (confirmation_ref IS NOT NULL)))),
    CONSTRAINT client_admission_bindings_confirmation_requires_auth CHECK (((base_confirmed_at IS NULL) OR ((auth_ceremony_session_id IS NOT NULL) AND (confirmation_ref IS NOT NULL)))),
    CONSTRAINT client_admission_bindings_one_parent CHECK ((num_nonnulls(authorization_transaction_id, step_up_ceremony_transaction_id) = 1)),
    CONSTRAINT client_admission_bindings_parent_purpose CHECK ((((authorization_transaction_id IS NULL) OR ((purpose)::text = ANY (ARRAY[('authentication_handoff'::character varying)::text, ('invitation_handoff'::character varying)::text]))) AND ((step_up_ceremony_transaction_id IS NULL) OR ((purpose)::text = ANY (ARRAY[('step_up_handoff'::character varying)::text, ('reauthentication_handoff'::character varying)::text, ('bootstrap_handoff'::character varying)::text, ('credential_registration_handoff'::character varying)::text, ('credential_change_handoff'::character varying)::text]))))),
    CONSTRAINT client_admission_bindings_redemption_pair CHECK ((((redeemed_at IS NULL) AND (admitted_auth_ceremony_session_id IS NULL)) OR ((redeemed_at IS NOT NULL) AND (admitted_auth_ceremony_session_id IS NOT NULL)))),
    CONSTRAINT client_admission_bindings_redemption_requires_confirmation CHECK (((redeemed_at IS NULL) OR (base_confirmed_at IS NOT NULL))),
    CONSTRAINT client_admission_bindings_step_up_token CHECK ((((purpose)::text <> ALL (ARRAY[('step_up_handoff'::character varying)::text, ('reauthentication_handoff'::character varying)::text, ('bootstrap_handoff'::character varying)::text, ('credential_registration_handoff'::character varying)::text, ('credential_change_handoff'::character varying)::text])) OR (base_token_id IS NOT NULL))),
    CONSTRAINT client_admission_bindings_terminal_exclusive CHECK ((NOT ((redeemed_at IS NOT NULL) AND (retired_at IS NOT NULL))))
);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN id SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN entry_ref SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN purpose SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN authorization_transaction_id SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN step_up_ceremony_transaction_id SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN base_token_id SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN base_browser_digest SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN auth_ceremony_session_id SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN confirmation_ref SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN base_confirmed_at SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN redeemed_at SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN admitted_auth_ceremony_session_id SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN retired_at SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN expires_at SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN created_at SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN updated_at SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN entry_intent SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN curfew_at SET (pg_attver=57287112);
ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN status_id SET (pg_attver=57287112);


--
-- Name: client_auth_admission_bindings_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_auth_admission_bindings_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_auth_admission_bindings_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_auth_admission_bindings_id_seq OWNED BY public.client_auth_admission_bindings.id;


--
-- Name: client_auth_bootstrap_tickets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_auth_bootstrap_tickets (
    parent_digest bytea NOT NULL,
    ticket_digest bytea NOT NULL,
    cookie_digest bytea NOT NULL,
    parent_transaction_id bigint NOT NULL,
    issued_at timestamp(6) with time zone NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    status character varying(8) NOT NULL,
    CONSTRAINT chk_client_auth_bootstrap_tickets_digests CHECK (((octet_length(parent_digest) = 32) AND (octet_length(ticket_digest) = 32) AND (octet_length(cookie_digest) = 32))),
    CONSTRAINT chk_client_auth_bootstrap_tickets_lifecycle CHECK (((issued_at < expires_at) AND ((status)::text = ANY ((ARRAY['issued'::character varying, 'spent'::character varying])::text[]))))
);
ALTER TABLE ONLY public.client_auth_bootstrap_tickets ALTER COLUMN parent_digest SET (pg_attver=1813393800);
ALTER TABLE ONLY public.client_auth_bootstrap_tickets ALTER COLUMN ticket_digest SET (pg_attver=1813393800);
ALTER TABLE ONLY public.client_auth_bootstrap_tickets ALTER COLUMN cookie_digest SET (pg_attver=1813393800);
ALTER TABLE ONLY public.client_auth_bootstrap_tickets ALTER COLUMN parent_transaction_id SET (pg_attver=1813393800);
ALTER TABLE ONLY public.client_auth_bootstrap_tickets ALTER COLUMN issued_at SET (pg_attver=1813393800);
ALTER TABLE ONLY public.client_auth_bootstrap_tickets ALTER COLUMN expires_at SET (pg_attver=1813393800);
ALTER TABLE ONLY public.client_auth_bootstrap_tickets ALTER COLUMN status SET (pg_attver=1813393800);


--
-- Name: client_auth_ceremony_session_statuses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_auth_ceremony_session_statuses (
    id bigint NOT NULL
);
ALTER TABLE ONLY public.client_auth_ceremony_session_statuses ALTER COLUMN id SET (pg_attver=57347120);


--
-- Name: client_auth_ceremony_session_statuses_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_auth_ceremony_session_statuses_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_auth_ceremony_session_statuses_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_auth_ceremony_session_statuses_id_seq OWNED BY public.client_auth_ceremony_session_statuses.id;


--
-- Name: client_auth_ceremony_sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_auth_ceremony_sessions (
    id bigint NOT NULL,
    sid_digest character varying(64) NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    revoked_at timestamp(6) with time zone,
    rotated_at timestamp(6) with time zone,
    previous_sid_digest character varying(64),
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    authorization_transaction_ref character varying,
    admitted_at timestamp(6) with time zone,
    completed_at timestamp(6) with time zone,
    cancelled_at timestamp(6) with time zone,
    authentication_method character varying,
    authentication_event_at timestamp(6) with time zone,
    admission_purpose character varying,
    step_up_ceremony_transaction_ref character varying,
    email_otp_context jsonb,
    status_id bigint NOT NULL,
    authentication_subject_ref character varying,
    authentication_epoch bigint,
    CONSTRAINT client_auth_admission_purpose_valid CHECK (((admission_purpose IS NULL) OR ((admission_purpose)::text = ANY (ARRAY[('authentication_handoff'::character varying)::text, ('invitation_handoff'::character varying)::text, ('step_up_handoff'::character varying)::text, ('reauthentication_handoff'::character varying)::text, ('bootstrap_handoff'::character varying)::text, ('credential_registration_handoff'::character varying)::text, ('credential_change_handoff'::character varying)::text])))),
    CONSTRAINT client_auth_ceremony_session_status_facts CHECK ((((status_id = 10) AND (admitted_at IS NULL) AND (authentication_method IS NULL) AND (authentication_event_at IS NULL) AND (revoked_at IS NULL) AND (completed_at IS NULL) AND (cancelled_at IS NULL)) OR ((status_id = 20) AND (admitted_at IS NOT NULL) AND (authentication_method IS NULL) AND (authentication_event_at IS NULL) AND (revoked_at IS NULL) AND (completed_at IS NULL) AND (cancelled_at IS NULL)) OR ((status_id = 30) AND (admitted_at IS NOT NULL) AND (authentication_method IS NOT NULL) AND (authentication_event_at IS NOT NULL) AND (revoked_at IS NULL) AND (completed_at IS NULL) AND (cancelled_at IS NULL)) OR ((status_id = ANY (ARRAY[(40)::bigint, (90)::bigint])) AND (revoked_at IS NOT NULL) AND (completed_at IS NULL) AND (cancelled_at IS NULL)) OR ((status_id = 91) AND (admitted_at IS NOT NULL) AND (revoked_at IS NULL) AND (completed_at IS NOT NULL) AND (cancelled_at IS NULL)) OR ((status_id = 92) AND (admitted_at IS NOT NULL) AND (authentication_method IS NULL) AND (authentication_event_at IS NULL) AND (revoked_at IS NULL) AND (completed_at IS NULL) AND (cancelled_at IS NOT NULL)) OR ((status_id = 93) AND (admitted_at IS NOT NULL) AND (authentication_method IS NOT NULL) AND (authentication_event_at IS NOT NULL) AND (revoked_at IS NULL) AND (completed_at IS NULL) AND (cancelled_at IS NOT NULL)))),
    CONSTRAINT client_auth_ceremony_sessions_admission_binding CHECK (((authorization_transaction_ref IS NULL) OR (admitted_at IS NOT NULL))),
    CONSTRAINT client_auth_ceremony_sessions_authentication_evidence_pair CHECK (((authentication_method IS NULL) = (authentication_event_at IS NULL))),
    CONSTRAINT client_auth_ceremony_sessions_authentication_method CHECK (((authentication_method IS NULL) OR ((authentication_method)::text = ANY (ARRAY[('email'::character varying)::text, ('telephone'::character varying)::text, ('secret'::character varying)::text, ('passkey'::character varying)::text, ('totp'::character varying)::text, ('google'::character varying)::text, ('apple'::character varying)::text, ('entra'::character varying)::text])))),
    CONSTRAINT client_auth_ceremony_sessions_one_terminal_timestamp CHECK ((num_nonnulls(revoked_at, completed_at, cancelled_at) <= 1)),
    CONSTRAINT client_auth_ceremony_sessions_authentication_epoch CHECK ((((authentication_subject_ref IS NULL) AND (authentication_epoch IS NULL)) OR ((authentication_subject_ref IS NOT NULL) AND (authentication_epoch IS NOT NULL) AND (authentication_epoch >= 0)))),
    CONSTRAINT client_auth_ceremony_sessions_subject_ref_valid CHECK (((authentication_subject_ref IS NULL) OR (((authentication_subject_ref)::text ~ '^[A-Za-z0-9_-]{21}$'::text) AND (((authentication_method)::text = 'passkey'::text) OR (((authentication_method)::text = 'google'::text) AND ((admission_purpose)::text = 'authentication_handoff'::text)))))),
    CONSTRAINT client_auth_ceremony_transaction_exclusive CHECK ((num_nonnulls(authorization_transaction_ref, step_up_ceremony_transaction_ref) <= 1)),
    CONSTRAINT client_auth_email_otp_context_shape CHECK (((email_otp_context IS NULL) OR (((jsonb_typeof(email_otp_context) = 'object'::text) AND (email_otp_context ?& ARRAY['version'::text, 'generation'::text, 'surface'::text, 'purpose'::text, 'sid_digest'::text, 'parent_kind'::text, 'parent_ref'::text, 'mode'::text, 'contact_ref'::text, 'owner_ref'::text, 'destination_digest'::text, 'binding_fact'::text, 'code_digest'::text, 'issued_at'::text, 'expires_at'::text, 'verified_at'::text, 'result_expires_at'::text]) AND ((email_otp_context -> 'version'::text) = '1'::jsonb) AND ((email_otp_context ->> 'generation'::text) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'::text) AND ((email_otp_context ->> 'mode'::text) = ANY (ARRAY['real'::text, 'fake'::text])) AND ((email_otp_context ->> 'code_digest'::text) ~ '^[0-9a-f]{64}$'::text) AND (jsonb_typeof((email_otp_context -> 'issued_at'::text)) = 'string'::text) AND (jsonb_typeof((email_otp_context -> 'expires_at'::text)) = 'string'::text) AND ((((email_otp_context -> 'verified_at'::text) = 'null'::jsonb) AND ((email_otp_context -> 'result_expires_at'::text) = 'null'::jsonb)) OR ((jsonb_typeof((email_otp_context -> 'verified_at'::text)) = 'string'::text) AND (jsonb_typeof((email_otp_context -> 'result_expires_at'::text)) = 'string'::text)))) IS TRUE)))
);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN id SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN sid_digest SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN expires_at SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN revoked_at SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN rotated_at SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN previous_sid_digest SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN created_at SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN updated_at SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN authorization_transaction_ref SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN admitted_at SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN completed_at SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN cancelled_at SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN authentication_method SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN authentication_event_at SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN admission_purpose SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN step_up_ceremony_transaction_ref SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN email_otp_context SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN status_id SET (pg_attver=57356608);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN authentication_subject_ref SET (pg_attver=2543212840);
ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN authentication_epoch SET (pg_attver=57356608);


--
-- Name: client_auth_ceremony_sessions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_auth_ceremony_sessions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_auth_ceremony_sessions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_auth_ceremony_sessions_id_seq OWNED BY public.client_auth_ceremony_sessions.id;


--
-- Name: client_device_sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_device_sessions (
    id bigint NOT NULL,
    public_id character varying(21) NOT NULL,
    dbsc_session_id_digest character varying,
    dbsc_public_key_thumbprint character varying,
    dbsc_bound_at timestamp(6) with time zone,
    dpop_jkt character varying,
    status_id bigint DEFAULT 1 NOT NULL,
    current_refresh_token_id bigint,
    refresh_token_family_id character varying,
    last_seen_at timestamp(6) with time zone,
    revoked_at timestamp(6) with time zone,
    revoke_reason character varying,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    last_network_hmac character varying,
    subject_public_id character varying(255) CONSTRAINT client_device_sessions_principal_public_id_not_null NOT NULL,
    CONSTRAINT chk_client_device_sessions_pid CHECK ((char_length((public_id)::text) = 21)),
    CONSTRAINT chk_client_device_sessions_subject_public_id_present CHECK (((subject_public_id)::text ~ '[^[:space:]]'::text))
);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN id SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN public_id SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN dbsc_session_id_digest SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN dbsc_public_key_thumbprint SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN dbsc_bound_at SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN dpop_jkt SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN status_id SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN current_refresh_token_id SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN refresh_token_family_id SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN last_seen_at SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN revoked_at SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN revoke_reason SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN created_at SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN updated_at SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN last_network_hmac SET (pg_attver=57405800);
ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN subject_public_id SET (pg_attver=57405800);


--
-- Name: client_device_sessions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_device_sessions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_device_sessions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_device_sessions_id_seq OWNED BY public.client_device_sessions.id;


--
-- Name: client_dpop_proof_states; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_dpop_proof_states (
    id bigint NOT NULL,
    jti character varying,
    jkt character varying,
    nonce character varying,
    htm character varying,
    htu character varying,
    seen_at timestamp(6) with time zone NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    nonce_used_at timestamp(6) with time zone,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.client_dpop_proof_states ALTER COLUMN id SET (pg_attver=57436168);
ALTER TABLE ONLY public.client_dpop_proof_states ALTER COLUMN jti SET (pg_attver=57436168);
ALTER TABLE ONLY public.client_dpop_proof_states ALTER COLUMN jkt SET (pg_attver=57436168);
ALTER TABLE ONLY public.client_dpop_proof_states ALTER COLUMN nonce SET (pg_attver=57436168);
ALTER TABLE ONLY public.client_dpop_proof_states ALTER COLUMN htm SET (pg_attver=57436168);
ALTER TABLE ONLY public.client_dpop_proof_states ALTER COLUMN htu SET (pg_attver=57436168);
ALTER TABLE ONLY public.client_dpop_proof_states ALTER COLUMN seen_at SET (pg_attver=57436168);
ALTER TABLE ONLY public.client_dpop_proof_states ALTER COLUMN expires_at SET (pg_attver=57436168);
ALTER TABLE ONLY public.client_dpop_proof_states ALTER COLUMN nonce_used_at SET (pg_attver=57436168);
ALTER TABLE ONLY public.client_dpop_proof_states ALTER COLUMN created_at SET (pg_attver=57436168);
ALTER TABLE ONLY public.client_dpop_proof_states ALTER COLUMN updated_at SET (pg_attver=57436168);


--
-- Name: client_dpop_proof_states_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_dpop_proof_states_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_dpop_proof_states_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_dpop_proof_states_id_seq OWNED BY public.client_dpop_proof_states.id;


--
-- Name: client_email_ceremony_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_email_ceremony_transactions (
    id bigint NOT NULL,
    transaction_id character varying NOT NULL,
    surface character varying NOT NULL,
    actor_ref character varying NOT NULL,
    session_ref character varying NOT NULL,
    operation character varying NOT NULL,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    grant_jti character varying NOT NULL,
    result_jti character varying,
    email_candidate_ref character varying,
    normalized_email_digest character varying,
    expires_at timestamp(6) with time zone NOT NULL,
    consumed_at timestamp(6) with time zone,
    lock_version bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    evp_nonce_digest character varying,
    evp_token_digest character varying,
    evp_outcome character varying,
    evp_failure_reason character varying,
    evp_issuer character varying,
    evp_issued_at timestamp(6) with time zone,
    evp_verified_at timestamp(6) with time zone,
    evp_consumed_at timestamp(6) with time zone,
    evp_attempt_count integer DEFAULT 0 NOT NULL,
    purpose character varying,
    otp_generation uuid,
    otp_verifier character varying,
    otp_expires_at timestamp(6) with time zone,
    otp_consumed_at timestamp(6) with time zone,
    otp_cancelled_at timestamp(6) with time zone,
    otp_receipt_verifier character varying,
    otp_result_expires_at timestamp(6) with time zone,
    bootstrap_ceremony_transaction_ref character varying,
    CONSTRAINT chk_client_email_ceremony_evp_attempt_count CHECK ((evp_attempt_count >= 0)),
    CONSTRAINT client_email_ceremony_transactions_otp_material CHECK (((otp_verifier IS NULL) OR ((purpose IS NOT NULL) AND (otp_generation IS NOT NULL) AND (otp_expires_at IS NOT NULL)))),
    CONSTRAINT client_email_ceremony_transactions_otp_purpose CHECK (((purpose IS NULL) OR ((purpose)::text = ANY (ARRAY[('sign_up'::character varying)::text, ('sign_in'::character varying)::text, ('recovery'::character varying)::text, ('withdrawal'::character varying)::text, ('credential_registration'::character varying)::text])))),
    CONSTRAINT client_email_otp_bootstrap_purpose CHECK (((bootstrap_ceremony_transaction_ref IS NULL) OR (((operation)::text = 'registration'::text) AND (purpose IS NOT NULL) AND ((purpose)::text = 'credential_registration'::text)))),
    CONSTRAINT client_email_otp_proof_shape CHECK (((otp_generation IS NULL) OR (((purpose IS NOT NULL) AND ((actor_ref)::text <> ''::text) AND ((session_ref)::text <> ''::text) AND (email_candidate_ref IS NOT NULL) AND ((email_candidate_ref)::text <> ''::text) AND ((normalized_email_digest IS NULL) OR ((normalized_email_digest)::text ~ '^[0-9a-f]{64}$'::text)) AND (otp_expires_at IS NOT NULL) AND isfinite(otp_expires_at) AND isfinite(expires_at) AND (((otp_consumed_at IS NULL) AND (otp_cancelled_at IS NULL) AND (otp_verifier IS NOT NULL) AND ((otp_verifier)::text ~ '^[0-9a-f]{64}$'::text) AND (otp_receipt_verifier IS NULL) AND (otp_result_expires_at IS NULL)) OR ((otp_consumed_at IS NOT NULL) AND isfinite(otp_consumed_at) AND (otp_consumed_at < otp_expires_at) AND (otp_cancelled_at IS NULL) AND (otp_verifier IS NULL) AND (otp_receipt_verifier IS NOT NULL) AND (otp_result_expires_at IS NOT NULL)) OR ((otp_cancelled_at IS NOT NULL) AND isfinite(otp_cancelled_at) AND (otp_consumed_at IS NULL) AND (otp_verifier IS NULL) AND (otp_receipt_verifier IS NULL) AND (otp_result_expires_at IS NULL)))) IS TRUE))),
    CONSTRAINT client_email_otp_receipt_bounds CHECK ((((otp_receipt_verifier IS NULL) AND (otp_result_expires_at IS NULL)) OR ((otp_receipt_verifier IS NOT NULL) AND ((otp_receipt_verifier)::text ~ '^[0-9a-f]{64}$'::text) AND (otp_consumed_at IS NOT NULL) AND (otp_cancelled_at IS NULL) AND (otp_verifier IS NULL) AND (otp_result_expires_at IS NOT NULL) AND isfinite(otp_result_expires_at) AND (otp_result_expires_at > otp_consumed_at) AND (otp_result_expires_at <= (otp_consumed_at + '00:01:00'::interval)) AND (otp_result_expires_at <= expires_at))))
);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN id SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN transaction_id SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN surface SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN actor_ref SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN session_ref SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN operation SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN status SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN grant_jti SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN result_jti SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN email_candidate_ref SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN normalized_email_digest SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN expires_at SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN consumed_at SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN lock_version SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN created_at SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN updated_at SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN evp_nonce_digest SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN evp_token_digest SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN evp_outcome SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN evp_failure_reason SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN evp_issuer SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN evp_issued_at SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN evp_verified_at SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN evp_consumed_at SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN evp_attempt_count SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN purpose SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN otp_generation SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN otp_verifier SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN otp_expires_at SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN otp_consumed_at SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN otp_cancelled_at SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN otp_receipt_verifier SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN otp_result_expires_at SET (pg_attver=57459640);
ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN bootstrap_ceremony_transaction_ref SET (pg_attver=57459640);


--
-- Name: client_email_ceremony_transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_email_ceremony_transactions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_email_ceremony_transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_email_ceremony_transactions_id_seq OWNED BY public.client_email_ceremony_transactions.id;


--
-- Name: client_emergency_sign_in_operations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_emergency_sign_in_operations (
    id bigint NOT NULL,
    operation_id uuid NOT NULL,
    credential_public_id character varying(21) CONSTRAINT client_emergency_sign_in_operatio_credential_public_id_not_null NOT NULL,
    client_token_id bigint NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.client_emergency_sign_in_operations ALTER COLUMN id SET (pg_attver=57527944);
ALTER TABLE ONLY public.client_emergency_sign_in_operations ALTER COLUMN operation_id SET (pg_attver=57527944);
ALTER TABLE ONLY public.client_emergency_sign_in_operations ALTER COLUMN credential_public_id SET (pg_attver=57527944);
ALTER TABLE ONLY public.client_emergency_sign_in_operations ALTER COLUMN client_token_id SET (pg_attver=57527944);
ALTER TABLE ONLY public.client_emergency_sign_in_operations ALTER COLUMN created_at SET (pg_attver=57527944);
ALTER TABLE ONLY public.client_emergency_sign_in_operations ALTER COLUMN updated_at SET (pg_attver=57527944);


--
-- Name: client_emergency_sign_in_operations_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_emergency_sign_in_operations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_emergency_sign_in_operations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_emergency_sign_in_operations_id_seq OWNED BY public.client_emergency_sign_in_operations.id;


--
-- Name: client_first_totp_enrollments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_first_totp_enrollments (
    id bigint NOT NULL,
    browser_digest character varying(64) NOT NULL,
    attempt_digest character varying(64) NOT NULL,
    payload text NOT NULL,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    failures integer DEFAULT 0 NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT first_totp_failures CHECK (((failures >= 0) AND (failures <= 5))),
    CONSTRAINT first_totp_status CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'verified'::character varying, 'submitted'::character varying, 'locked'::character varying])::text[])))
);
ALTER TABLE ONLY public.client_first_totp_enrollments ALTER COLUMN id SET (pg_attver=15757904568);
ALTER TABLE ONLY public.client_first_totp_enrollments ALTER COLUMN browser_digest SET (pg_attver=15757904568);
ALTER TABLE ONLY public.client_first_totp_enrollments ALTER COLUMN attempt_digest SET (pg_attver=15757904568);
ALTER TABLE ONLY public.client_first_totp_enrollments ALTER COLUMN payload SET (pg_attver=15757904568);
ALTER TABLE ONLY public.client_first_totp_enrollments ALTER COLUMN status SET (pg_attver=15757904568);
ALTER TABLE ONLY public.client_first_totp_enrollments ALTER COLUMN failures SET (pg_attver=15757904568);
ALTER TABLE ONLY public.client_first_totp_enrollments ALTER COLUMN expires_at SET (pg_attver=15757904568);
ALTER TABLE ONLY public.client_first_totp_enrollments ALTER COLUMN created_at SET (pg_attver=15757904568);
ALTER TABLE ONLY public.client_first_totp_enrollments ALTER COLUMN updated_at SET (pg_attver=15757904568);


--
-- Name: client_first_totp_enrollments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_first_totp_enrollments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_first_totp_enrollments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_first_totp_enrollments_id_seq OWNED BY public.client_first_totp_enrollments.id;


--
-- Name: client_oauth_callback_states; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oauth_callback_states (
    id bigint CONSTRAINT client_social_callback_states_id_not_null NOT NULL,
    state_digest character varying CONSTRAINT client_social_callback_states_state_digest_not_null NOT NULL,
    provider character varying CONSTRAINT client_social_callback_states_provider_not_null NOT NULL,
    intent character varying,
    issued_at timestamp(6) with time zone CONSTRAINT client_social_callback_states_issued_at_not_null NOT NULL,
    expires_at timestamp(6) with time zone CONSTRAINT client_social_callback_states_expires_at_not_null NOT NULL,
    consumed_at timestamp(6) with time zone,
    created_at timestamp(6) with time zone CONSTRAINT client_social_callback_states_created_at_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT client_social_callback_states_updated_at_not_null NOT NULL
);
ALTER TABLE ONLY public.client_oauth_callback_states ALTER COLUMN id SET (pg_attver=57543712);
ALTER TABLE ONLY public.client_oauth_callback_states ALTER COLUMN state_digest SET (pg_attver=57543712);
ALTER TABLE ONLY public.client_oauth_callback_states ALTER COLUMN provider SET (pg_attver=57543712);
ALTER TABLE ONLY public.client_oauth_callback_states ALTER COLUMN intent SET (pg_attver=57543712);
ALTER TABLE ONLY public.client_oauth_callback_states ALTER COLUMN issued_at SET (pg_attver=57543712);
ALTER TABLE ONLY public.client_oauth_callback_states ALTER COLUMN expires_at SET (pg_attver=57543712);
ALTER TABLE ONLY public.client_oauth_callback_states ALTER COLUMN consumed_at SET (pg_attver=57543712);
ALTER TABLE ONLY public.client_oauth_callback_states ALTER COLUMN created_at SET (pg_attver=57543712);
ALTER TABLE ONLY public.client_oauth_callback_states ALTER COLUMN updated_at SET (pg_attver=57543712);


--
-- Name: client_oauth_callback_states_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_oauth_callback_states_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_oauth_callback_states_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_oauth_callback_states_id_seq OWNED BY public.client_oauth_callback_states.id;


--
-- Name: client_oidc_authorization_codes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_authorization_codes (
    transaction_id bigint NOT NULL,
    code_digest bytea NOT NULL,
    issued_at timestamp(6) with time zone NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT chk_client_oidc_authorization_code_digest CHECK ((octet_length(code_digest) = 32)),
    CONSTRAINT chk_client_oidc_authorization_code_expiry CHECK (((issued_at < expires_at) AND (expires_at <= (issued_at + '00:01:00'::interval))))
);
ALTER TABLE ONLY public.client_oidc_authorization_codes ALTER COLUMN transaction_id SET (pg_attver=1813327872);
ALTER TABLE ONLY public.client_oidc_authorization_codes ALTER COLUMN code_digest SET (pg_attver=1813327872);
ALTER TABLE ONLY public.client_oidc_authorization_codes ALTER COLUMN issued_at SET (pg_attver=1813327872);
ALTER TABLE ONLY public.client_oidc_authorization_codes ALTER COLUMN expires_at SET (pg_attver=1813327872);


--
-- Name: client_oidc_authorization_codes_transaction_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_oidc_authorization_codes_transaction_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_oidc_authorization_codes_transaction_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_oidc_authorization_codes_transaction_id_seq OWNED BY public.client_oidc_authorization_codes.transaction_id;


--
-- Name: client_oidc_authorization_pkce_challenges; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_authorization_pkce_challenges (
    id bigint NOT NULL,
    oidc_authorization_transaction_id bigint CONSTRAINT client_oidc_authorization_p_oidc_authorization_transac_not_null NOT NULL,
    code_challenge character varying(43) CONSTRAINT client_oidc_authorization_pkce_challeng_code_challenge_not_null NOT NULL,
    code_challenge_method character varying(8) CONSTRAINT client_oidc_authorization_pkce_c_code_challenge_method_not_null NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT chk_client_oidc_pkce_challenge CHECK (((code_challenge)::text ~ '^[A-Za-z0-9_-]{43}$'::text)),
    CONSTRAINT chk_client_oidc_pkce_method CHECK (((code_challenge_method)::text = 'S256'::text))
);
ALTER TABLE ONLY public.client_oidc_authorization_pkce_challenges ALTER COLUMN id SET (pg_attver=57567936);
ALTER TABLE ONLY public.client_oidc_authorization_pkce_challenges ALTER COLUMN oidc_authorization_transaction_id SET (pg_attver=57567936);
ALTER TABLE ONLY public.client_oidc_authorization_pkce_challenges ALTER COLUMN code_challenge SET (pg_attver=57567936);
ALTER TABLE ONLY public.client_oidc_authorization_pkce_challenges ALTER COLUMN code_challenge_method SET (pg_attver=57567936);
ALTER TABLE ONLY public.client_oidc_authorization_pkce_challenges ALTER COLUMN created_at SET (pg_attver=57567936);
ALTER TABLE ONLY public.client_oidc_authorization_pkce_challenges ALTER COLUMN updated_at SET (pg_attver=57567936);


--
-- Name: client_oidc_authorization_pkce_challenges_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_oidc_authorization_pkce_challenges_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_oidc_authorization_pkce_challenges_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_oidc_authorization_pkce_challenges_id_seq OWNED BY public.client_oidc_authorization_pkce_challenges.id;


--
-- Name: client_oidc_authorization_transaction_statuses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_authorization_transaction_statuses (
    id bigint NOT NULL
);
ALTER TABLE ONLY public.client_oidc_authorization_transaction_statuses ALTER COLUMN id SET (pg_attver=57592240);


--
-- Name: client_oidc_authorization_transaction_statuses_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_oidc_authorization_transaction_statuses_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_oidc_authorization_transaction_statuses_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_oidc_authorization_transaction_statuses_id_seq OWNED BY public.client_oidc_authorization_transaction_statuses.id;


--
-- Name: client_oidc_authorization_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_authorization_transactions (
    id bigint NOT NULL,
    transaction_id character varying NOT NULL,
    surface character varying NOT NULL,
    intent character varying NOT NULL,
    client_id character varying NOT NULL,
    redirect_uri character varying NOT NULL,
    response_type character varying NOT NULL,
    scope character varying NOT NULL,
    state character varying NOT NULL,
    nonce character varying NOT NULL,
    login_challenge character varying NOT NULL,
    login_challenge_expires_at timestamp(6) with time zone CONSTRAINT client_oidc_authorization_t_login_challenge_expires_at_not_null NOT NULL,
    authenticated_at timestamp(6) with time zone,
    actor_ref character varying,
    session_ref character varying,
    auth_method character varying,
    acr character varying,
    consumed_at timestamp(6) with time zone,
    expires_at timestamp(6) with time zone NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    oidc_prompt character varying,
    oidc_max_age integer,
    result_generation integer DEFAULT 0 CONSTRAINT client_oidc_authorization_transactio_result_generation_not_null NOT NULL,
    result_digest character varying(64),
    result_expires_at timestamp(6) with time zone,
    result_consumed_at timestamp(6) with time zone,
    browser_session_ref character varying,
    base_finalized_at timestamp(6) with time zone,
    authorization_grant_redeemed_at timestamp(6) with time zone,
    secret_sign_in_flow_id bigint,
    canceled_at timestamp with time zone,
    cancellation_handoff_digest character varying(64),
    cancellation_handoff_ref uuid,
    cancellation_handoff_ciphertext text,
    status_id bigint NOT NULL,
    CONSTRAINT chk_client_oidc_txns_max_age CHECK ((oidc_max_age >= 0)),
    CONSTRAINT chk_client_oidc_txns_response_type CHECK (((response_type)::text = 'code'::text)),
    CONSTRAINT client_oidc_auth_cancellation_handoff_pair CHECK ((((cancellation_handoff_ref IS NULL) AND (cancellation_handoff_ciphertext IS NULL)) OR ((cancellation_handoff_ref IS NOT NULL) AND (cancellation_handoff_ciphertext IS NOT NULL)))),
    CONSTRAINT client_oidc_auth_cancellation_handoff_valid CHECK (((cancellation_handoff_digest IS NULL) OR ((cancellation_handoff_digest)::text ~ '^[0-9a-f]{64}$'::text))),
    CONSTRAINT client_oidc_auth_transactions_result_generation_nonnegative CHECK ((result_generation >= 0)),
    CONSTRAINT client_oidc_authorization_transaction_status_facts CHECK ((((status_id = 10) AND (authenticated_at IS NULL) AND (consumed_at IS NULL) AND (canceled_at IS NULL) AND (base_finalized_at IS NULL) AND (browser_session_ref IS NULL)) OR ((status_id = 20) AND (authenticated_at IS NOT NULL) AND (consumed_at IS NULL) AND (canceled_at IS NULL) AND (base_finalized_at IS NULL) AND (browser_session_ref IS NULL)) OR ((status_id = 30) AND (authenticated_at IS NOT NULL) AND (consumed_at IS NOT NULL) AND (canceled_at IS NULL) AND (((base_finalized_at IS NULL) AND (browser_session_ref IS NULL)) OR ((base_finalized_at IS NOT NULL) AND (browser_session_ref IS NOT NULL)))) OR ((status_id = 90) AND (canceled_at IS NOT NULL) AND (consumed_at IS NULL) AND (base_finalized_at IS NULL) AND (browser_session_ref IS NULL))))
);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN id SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN transaction_id SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN surface SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN intent SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN client_id SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN redirect_uri SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN response_type SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN scope SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN state SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN nonce SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN login_challenge SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN login_challenge_expires_at SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN authenticated_at SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN actor_ref SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN session_ref SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN auth_method SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN acr SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN consumed_at SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN expires_at SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN created_at SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN updated_at SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN oidc_prompt SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN oidc_max_age SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN result_generation SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN result_digest SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN result_expires_at SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN result_consumed_at SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN browser_session_ref SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN base_finalized_at SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN authorization_grant_redeemed_at SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN secret_sign_in_flow_id SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN canceled_at SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN cancellation_handoff_digest SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN cancellation_handoff_ref SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN cancellation_handoff_ciphertext SET (pg_attver=57601824);
ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN status_id SET (pg_attver=57601824);


--
-- Name: client_oidc_authorization_transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_oidc_authorization_transactions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_oidc_authorization_transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_oidc_authorization_transactions_id_seq OWNED BY public.client_oidc_authorization_transactions.id;


--
-- Name: client_oidc_connections; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_connections (
    id bigint CONSTRAINT user_oidc_connections_id_not_null NOT NULL,
    public_id character varying(21) CONSTRAINT user_oidc_connections_public_id_not_null NOT NULL,
    user_id bigint CONSTRAINT user_oidc_connections_user_id_not_null NOT NULL,
    client_id character varying(64) CONSTRAINT user_oidc_connections_client_id_not_null NOT NULL,
    scope character varying,
    last_used_at timestamp(6) with time zone,
    revoked_at timestamp(6) with time zone,
    created_at timestamp(6) with time zone CONSTRAINT user_oidc_connections_created_at_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT user_oidc_connections_updated_at_not_null NOT NULL,
    CONSTRAINT chk_client_oidc_connections_pid CHECK ((char_length((public_id)::text) = 21))
);
ALTER TABLE ONLY public.client_oidc_connections ALTER COLUMN id SET (pg_attver=57658056);
ALTER TABLE ONLY public.client_oidc_connections ALTER COLUMN public_id SET (pg_attver=57658056);
ALTER TABLE ONLY public.client_oidc_connections ALTER COLUMN user_id SET (pg_attver=57658056);
ALTER TABLE ONLY public.client_oidc_connections ALTER COLUMN client_id SET (pg_attver=57658056);
ALTER TABLE ONLY public.client_oidc_connections ALTER COLUMN scope SET (pg_attver=57658056);
ALTER TABLE ONLY public.client_oidc_connections ALTER COLUMN last_used_at SET (pg_attver=57658056);
ALTER TABLE ONLY public.client_oidc_connections ALTER COLUMN revoked_at SET (pg_attver=57658056);
ALTER TABLE ONLY public.client_oidc_connections ALTER COLUMN created_at SET (pg_attver=57658056);
ALTER TABLE ONLY public.client_oidc_connections ALTER COLUMN updated_at SET (pg_attver=57658056);


--
-- Name: client_oidc_connections_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_oidc_connections_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_oidc_connections_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_oidc_connections_id_seq OWNED BY public.client_oidc_connections.id;


--
-- Name: client_oidc_par_contexts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_par_contexts (
    transaction_id bigint NOT NULL,
    issuer text NOT NULL,
    realm character varying(3) NOT NULL,
    dpop_jkt character varying(43) NOT NULL,
    prompt character varying(16) NOT NULL,
    max_age integer NOT NULL,
    browser_digest bytea NOT NULL,
    CONSTRAINT chk_client_oidc_par_context_binding CHECK (((((dpop_jkt)::text = ''::text) OR ((dpop_jkt)::text ~ '^[A-Za-z0-9_-]{43}$'::text)) AND (octet_length(browser_digest) = 32))),
    CONSTRAINT chk_client_oidc_par_context_issuer_realm CHECK (((issuer ~~ 'https://%'::text) AND ((realm)::text = 'app'::text))),
    CONSTRAINT chk_client_oidc_par_context_options CHECK ((((prompt)::text = ANY ((ARRAY['omitted'::character varying, 'none'::character varying, 'login'::character varying, 'create'::character varying])::text[])) AND (max_age >= '-1'::integer)))
);
ALTER TABLE ONLY public.client_oidc_par_contexts ALTER COLUMN transaction_id SET (pg_attver=1813260400);
ALTER TABLE ONLY public.client_oidc_par_contexts ALTER COLUMN issuer SET (pg_attver=1813260400);
ALTER TABLE ONLY public.client_oidc_par_contexts ALTER COLUMN realm SET (pg_attver=1813260400);
ALTER TABLE ONLY public.client_oidc_par_contexts ALTER COLUMN dpop_jkt SET (pg_attver=1813260400);
ALTER TABLE ONLY public.client_oidc_par_contexts ALTER COLUMN prompt SET (pg_attver=1813260400);
ALTER TABLE ONLY public.client_oidc_par_contexts ALTER COLUMN max_age SET (pg_attver=1813260400);
ALTER TABLE ONLY public.client_oidc_par_contexts ALTER COLUMN browser_digest SET (pg_attver=1813260400);


--
-- Name: client_oidc_par_contexts_transaction_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_oidc_par_contexts_transaction_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_oidc_par_contexts_transaction_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_oidc_par_contexts_transaction_id_seq OWNED BY public.client_oidc_par_contexts.transaction_id;


--
-- Name: client_oidc_par_receipts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_par_receipts (
    reference_digest bytea NOT NULL,
    transaction_id bigint NOT NULL,
    original_location text NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT chk_client_oidc_par_receipt_digest CHECK ((octet_length(reference_digest) = 32)),
    CONSTRAINT chk_client_oidc_par_receipt_https CHECK ((original_location ~~ 'https://%'::text))
);
ALTER TABLE ONLY public.client_oidc_par_receipts ALTER COLUMN reference_digest SET (pg_attver=1813295536);
ALTER TABLE ONLY public.client_oidc_par_receipts ALTER COLUMN transaction_id SET (pg_attver=1813295536);
ALTER TABLE ONLY public.client_oidc_par_receipts ALTER COLUMN original_location SET (pg_attver=1813295536);
ALTER TABLE ONLY public.client_oidc_par_receipts ALTER COLUMN expires_at SET (pg_attver=1813295536);


--
-- Name: client_oidc_pushed_requests; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_pushed_requests (
    reference_digest bytea NOT NULL,
    issuer text NOT NULL,
    realm character varying(3) NOT NULL,
    client_id character varying(64) NOT NULL,
    redirect_uri text NOT NULL,
    scope text NOT NULL,
    state text NOT NULL,
    nonce text NOT NULL,
    dpop_jkt character varying(43) NOT NULL,
    code_challenge character varying(43) NOT NULL,
    code_challenge_method character varying(8) NOT NULL,
    prompt character varying(16) NOT NULL,
    max_age integer NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    entry_intent character varying(8) DEFAULT 'omitted'::character varying NOT NULL,
    CONSTRAINT chk_client_oidc_par_entry_intent CHECK (((entry_intent)::text = ANY ((ARRAY['omitted'::character varying, 'sign_in'::character varying, 'sign_up'::character varying])::text[]))),
    CONSTRAINT chk_client_oidc_pushed_request_digest CHECK ((octet_length(reference_digest) = 32)),
    CONSTRAINT chk_client_oidc_pushed_request_expiry CHECK ((expires_at = (created_at + '00:01:00'::interval))),
    CONSTRAINT chk_client_oidc_pushed_request_https CHECK (((issuer ~~ 'https://%'::text) AND (redirect_uri ~~ 'https://%'::text))),
    CONSTRAINT chk_client_oidc_pushed_request_openid CHECK ((scope ~ '(^|[[:space:]])openid([[:space:]]|$)'::text)),
    CONSTRAINT chk_client_oidc_pushed_request_options CHECK ((((prompt)::text = ANY ((ARRAY['omitted'::character varying, 'none'::character varying, 'login'::character varying, 'create'::character varying])::text[])) AND (max_age >= '-1'::integer))),
    CONSTRAINT chk_client_oidc_pushed_request_proofs CHECK (((((dpop_jkt)::text = ''::text) OR ((dpop_jkt)::text ~ '^[A-Za-z0-9_-]{43}$'::text)) AND ((code_challenge)::text ~ '^[A-Za-z0-9_-]{43}$'::text) AND ((code_challenge_method)::text = 'S256'::text))),
    CONSTRAINT chk_client_oidc_pushed_request_realm CHECK (((realm)::text = 'app'::text)),
    CONSTRAINT chk_client_oidc_pushed_request_required CHECK ((length((client_id)::text) > 0))
);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN reference_digest SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN issuer SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN realm SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN client_id SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN redirect_uri SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN scope SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN state SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN nonce SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN dpop_jkt SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN code_challenge SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN code_challenge_method SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN prompt SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN max_age SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN created_at SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN expires_at SET (pg_attver=1813205296);
ALTER TABLE ONLY public.client_oidc_pushed_requests ALTER COLUMN entry_intent SET (pg_attver=9052974520);


--
-- Name: client_oidc_session_resolutions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_session_resolutions (
    id bigint NOT NULL,
    transaction_id bigint NOT NULL,
    admission_binding_id bigint NOT NULL,
    subject_public_id character varying(21) NOT NULL,
    result_generation integer NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    status character varying(9) NOT NULL,
    CONSTRAINT chk_client_oidc_resolution_generation CHECK ((result_generation > 0)),
    CONSTRAINT chk_client_oidc_resolution_status CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'resolved'::character varying, 'cancelled'::character varying, 'expired'::character varying])::text[]))),
    CONSTRAINT chk_client_oidc_resolution_subject CHECK (((subject_public_id)::text ~ '^[A-Za-z0-9_-]{21}$'::text))
);
ALTER TABLE ONLY public.client_oidc_session_resolutions ALTER COLUMN id SET (pg_attver=6690048712);
ALTER TABLE ONLY public.client_oidc_session_resolutions ALTER COLUMN transaction_id SET (pg_attver=6690048712);
ALTER TABLE ONLY public.client_oidc_session_resolutions ALTER COLUMN admission_binding_id SET (pg_attver=6690048712);
ALTER TABLE ONLY public.client_oidc_session_resolutions ALTER COLUMN subject_public_id SET (pg_attver=6690048712);
ALTER TABLE ONLY public.client_oidc_session_resolutions ALTER COLUMN result_generation SET (pg_attver=6690048712);
ALTER TABLE ONLY public.client_oidc_session_resolutions ALTER COLUMN expires_at SET (pg_attver=6690048712);
ALTER TABLE ONLY public.client_oidc_session_resolutions ALTER COLUMN status SET (pg_attver=6690048712);


--
-- Name: client_oidc_session_resolutions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_oidc_session_resolutions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_oidc_session_resolutions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_oidc_session_resolutions_id_seq OWNED BY public.client_oidc_session_resolutions.id;


--
-- Name: client_oidc_sign_toggle_references; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_sign_toggle_references (
    reference_digest bytea NOT NULL,
    authorization_transaction_id bigint CONSTRAINT client_oidc_sign_toggle_ref_authorization_transaction__not_null NOT NULL,
    entry_intent character varying(8) NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT chk_client_oidc_toggle_digest CHECK ((octet_length(reference_digest) = 32)),
    CONSTRAINT chk_client_oidc_toggle_entry_intent CHECK (((entry_intent)::text = ANY ((ARRAY['sign_in'::character varying, 'sign_up'::character varying])::text[])))
);
ALTER TABLE ONLY public.client_oidc_sign_toggle_references ALTER COLUMN reference_digest SET (pg_attver=9052981840);
ALTER TABLE ONLY public.client_oidc_sign_toggle_references ALTER COLUMN authorization_transaction_id SET (pg_attver=9052981840);
ALTER TABLE ONLY public.client_oidc_sign_toggle_references ALTER COLUMN entry_intent SET (pg_attver=9052981840);
ALTER TABLE ONLY public.client_oidc_sign_toggle_references ALTER COLUMN expires_at SET (pg_attver=9052981840);


--
-- Name: client_oidc_step_up_bindings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_step_up_bindings (
    authorization_transaction_id bigint CONSTRAINT client_oidc_step_up_binding_authorization_transaction__not_null NOT NULL,
    step_up_ceremony_transaction_id bigint CONSTRAINT client_oidc_step_up_binding_step_up_ceremony_transacti_not_null NOT NULL,
    grant_id bigint NOT NULL
);
ALTER TABLE ONLY public.client_oidc_step_up_bindings ALTER COLUMN authorization_transaction_id SET (pg_attver=10507610104);
ALTER TABLE ONLY public.client_oidc_step_up_bindings ALTER COLUMN step_up_ceremony_transaction_id SET (pg_attver=10507610104);
ALTER TABLE ONLY public.client_oidc_step_up_bindings ALTER COLUMN grant_id SET (pg_attver=10507610104);


--
-- Name: client_oidc_step_up_bindings_authorization_transaction_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_oidc_step_up_bindings_authorization_transaction_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_oidc_step_up_bindings_authorization_transaction_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_oidc_step_up_bindings_authorization_transaction_id_seq OWNED BY public.client_oidc_step_up_bindings.authorization_transaction_id;


--
-- Name: client_oidc_step_up_requests; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_step_up_requests (
    reference_digest bytea NOT NULL,
    claims_digest bytea NOT NULL,
    acr text NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT chk_client_oidc_step_up_request_shape CHECK (((octet_length(claims_digest) = 32) AND (expires_at > created_at)))
);
ALTER TABLE ONLY public.client_oidc_step_up_requests ALTER COLUMN reference_digest SET (pg_attver=10507578568);
ALTER TABLE ONLY public.client_oidc_step_up_requests ALTER COLUMN claims_digest SET (pg_attver=10507578568);
ALTER TABLE ONLY public.client_oidc_step_up_requests ALTER COLUMN acr SET (pg_attver=10507578568);
ALTER TABLE ONLY public.client_oidc_step_up_requests ALTER COLUMN created_at SET (pg_attver=10507578568);
ALTER TABLE ONLY public.client_oidc_step_up_requests ALTER COLUMN expires_at SET (pg_attver=10507578568);


--
-- Name: client_passkey_ceremony_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_passkey_ceremony_transactions (
    id bigint NOT NULL,
    transaction_id character varying NOT NULL,
    surface character varying NOT NULL,
    actor_ref character varying NOT NULL,
    session_ref character varying NOT NULL,
    operation character varying NOT NULL,
    rp_id character varying NOT NULL,
    origin character varying NOT NULL,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    grant_jti character varying NOT NULL,
    result_jti character varying,
    credential_candidate_ref character varying,
    credential_candidate_digest character varying,
    expires_at timestamp(6) with time zone NOT NULL,
    consumed_at timestamp(6) with time zone,
    lock_version bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    step_up_ceremony_transaction_ref character varying
);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN id SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN transaction_id SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN surface SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN actor_ref SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN session_ref SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN operation SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN rp_id SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN origin SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN status SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN grant_jti SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN result_jti SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN credential_candidate_ref SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN credential_candidate_digest SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN expires_at SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN consumed_at SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN lock_version SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN created_at SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN updated_at SET (pg_attver=57683656);
ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN step_up_ceremony_transaction_ref SET (pg_attver=57683656);


--
-- Name: client_passkey_ceremony_transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_passkey_ceremony_transactions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_passkey_ceremony_transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_passkey_ceremony_transactions_id_seq OWNED BY public.client_passkey_ceremony_transactions.id;


--
-- Name: client_secret_credential_ceremony_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_secret_credential_ceremony_transactions (
    id bigint NOT NULL,
    transaction_id character varying CONSTRAINT client_secret_credential_ceremony_trans_transaction_id_not_null NOT NULL,
    surface character varying NOT NULL,
    actor_ref character varying CONSTRAINT client_secret_credential_ceremony_transactio_actor_ref_not_null NOT NULL,
    session_ref character varying CONSTRAINT client_secret_credential_ceremony_transact_session_ref_not_null NOT NULL,
    operation character varying CONSTRAINT client_secret_credential_ceremony_transactio_operation_not_null NOT NULL,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    grant_jti character varying CONSTRAINT client_secret_credential_ceremony_transactio_grant_jti_not_null NOT NULL,
    result_jti character varying,
    credential_candidate_ref character varying,
    credential_candidate_digest character varying,
    expires_at timestamp(6) with time zone CONSTRAINT client_secret_credential_ceremony_transacti_expires_at_not_null NOT NULL,
    consumed_at timestamp(6) with time zone,
    lock_version bigint DEFAULT 0 CONSTRAINT client_secret_credential_ceremony_transac_lock_version_not_null NOT NULL,
    created_at timestamp(6) with time zone CONSTRAINT client_secret_credential_ceremony_transacti_created_at_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT client_secret_credential_ceremony_transacti_updated_at_not_null NOT NULL
);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN id SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN transaction_id SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN surface SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN actor_ref SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN session_ref SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN operation SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN status SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN grant_jti SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN result_jti SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN credential_candidate_ref SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN credential_candidate_digest SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN expires_at SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN consumed_at SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN lock_version SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN created_at SET (pg_attver=57722744);
ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN updated_at SET (pg_attver=57722744);


--
-- Name: client_secret_credential_ceremony_transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_secret_credential_ceremony_transactions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_secret_credential_ceremony_transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_secret_credential_ceremony_transactions_id_seq OWNED BY public.client_secret_credential_ceremony_transactions.id;


--
-- Name: client_secret_sign_in_receipts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_secret_sign_in_receipts (
    id bigint NOT NULL,
    operation_id uuid NOT NULL,
    credential_ref character varying(21) NOT NULL,
    client_ref character varying(21) NOT NULL,
    sign_in_flow_id bigint NOT NULL,
    root_token_ref character varying(21) NOT NULL,
    committed_at timestamp(6) with time zone NOT NULL,
    discard_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp with time zone NOT NULL,
    purge_eligible_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp with time zone NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.client_secret_sign_in_receipts ALTER COLUMN id SET (pg_attver=57756216);
ALTER TABLE ONLY public.client_secret_sign_in_receipts ALTER COLUMN operation_id SET (pg_attver=57756216);
ALTER TABLE ONLY public.client_secret_sign_in_receipts ALTER COLUMN credential_ref SET (pg_attver=57756216);
ALTER TABLE ONLY public.client_secret_sign_in_receipts ALTER COLUMN client_ref SET (pg_attver=57756216);
ALTER TABLE ONLY public.client_secret_sign_in_receipts ALTER COLUMN sign_in_flow_id SET (pg_attver=57756216);
ALTER TABLE ONLY public.client_secret_sign_in_receipts ALTER COLUMN root_token_ref SET (pg_attver=57756216);
ALTER TABLE ONLY public.client_secret_sign_in_receipts ALTER COLUMN committed_at SET (pg_attver=57756216);
ALTER TABLE ONLY public.client_secret_sign_in_receipts ALTER COLUMN discard_at SET (pg_attver=57756216);
ALTER TABLE ONLY public.client_secret_sign_in_receipts ALTER COLUMN purge_eligible_at SET (pg_attver=57756216);
ALTER TABLE ONLY public.client_secret_sign_in_receipts ALTER COLUMN created_at SET (pg_attver=57756216);
ALTER TABLE ONLY public.client_secret_sign_in_receipts ALTER COLUMN updated_at SET (pg_attver=57756216);


--
-- Name: client_secret_sign_in_receipts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_secret_sign_in_receipts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_secret_sign_in_receipts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_secret_sign_in_receipts_id_seq OWNED BY public.client_secret_sign_in_receipts.id;


--
-- Name: client_sensitive_admission_attachments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_sensitive_admission_attachments (
    id bigint NOT NULL,
    sensitive_admission_id bigint CONSTRAINT client_sensitive_admission_atta_sensitive_admission_id_not_null NOT NULL,
    auth_ceremony_session_digest character varying(64) CONSTRAINT client_sensitive_admission__auth_ceremony_session_dige_not_null NOT NULL,
    confirmation_ref uuid CONSTRAINT client_sensitive_admission_attachment_confirmation_ref_not_null NOT NULL,
    attached_at timestamp with time zone NOT NULL,
    CONSTRAINT client_sensitive_attach_digest CHECK (((auth_ceremony_session_digest)::text ~ '^[0-9a-f]{64}$'::text))
);
ALTER TABLE ONLY public.client_sensitive_admission_attachments ALTER COLUMN id SET (pg_attver=57779976);
ALTER TABLE ONLY public.client_sensitive_admission_attachments ALTER COLUMN sensitive_admission_id SET (pg_attver=57779976);
ALTER TABLE ONLY public.client_sensitive_admission_attachments ALTER COLUMN auth_ceremony_session_digest SET (pg_attver=57779976);
ALTER TABLE ONLY public.client_sensitive_admission_attachments ALTER COLUMN confirmation_ref SET (pg_attver=57779976);
ALTER TABLE ONLY public.client_sensitive_admission_attachments ALTER COLUMN attached_at SET (pg_attver=57779976);


--
-- Name: client_sensitive_admission_attachments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_sensitive_admission_attachments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_sensitive_admission_attachments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_sensitive_admission_attachments_id_seq OWNED BY public.client_sensitive_admission_attachments.id;


--
-- Name: client_sensitive_admission_audit_attempts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_sensitive_admission_audit_attempts (
    id bigint NOT NULL,
    outbox_id bigint NOT NULL,
    attempt_number integer CONSTRAINT client_sensitive_admission_audit_attemp_attempt_number_not_null NOT NULL,
    attempted_at timestamp with time zone NOT NULL,
    outcome character varying(16) NOT NULL,
    failure_code character varying(64) NOT NULL,
    CONSTRAINT client_sensitive_attempt_failure CHECK ((((failure_code)::text = ANY (ARRAY[('none'::character varying)::text, ('chronicle_unavailable'::character varying)::text, ('retention_policy_missing'::character varying)::text, ('event_identity_conflict'::character varying)::text, ('chronicle_record_invalid'::character varying)::text, ('delivery_failed'::character varying)::text])) AND (((outcome)::text <> 'delivered'::text) OR ((failure_code)::text = 'none'::text)))),
    CONSTRAINT client_sensitive_attempt_outcome CHECK (((attempt_number > 0) AND ((outcome)::text = ANY (ARRAY[('delivered'::character varying)::text, ('failed'::character varying)::text]))))
);
ALTER TABLE ONLY public.client_sensitive_admission_audit_attempts ALTER COLUMN id SET (pg_attver=57796400);
ALTER TABLE ONLY public.client_sensitive_admission_audit_attempts ALTER COLUMN outbox_id SET (pg_attver=57796400);
ALTER TABLE ONLY public.client_sensitive_admission_audit_attempts ALTER COLUMN attempt_number SET (pg_attver=57796400);
ALTER TABLE ONLY public.client_sensitive_admission_audit_attempts ALTER COLUMN attempted_at SET (pg_attver=57796400);
ALTER TABLE ONLY public.client_sensitive_admission_audit_attempts ALTER COLUMN outcome SET (pg_attver=57796400);
ALTER TABLE ONLY public.client_sensitive_admission_audit_attempts ALTER COLUMN failure_code SET (pg_attver=57796400);


--
-- Name: client_sensitive_admission_audit_attempts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_sensitive_admission_audit_attempts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_sensitive_admission_audit_attempts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_sensitive_admission_audit_attempts_id_seq OWNED BY public.client_sensitive_admission_audit_attempts.id;


--
-- Name: client_sensitive_admission_audit_outboxes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_sensitive_admission_audit_outboxes (
    id bigint NOT NULL,
    event_uuid uuid NOT NULL,
    event_type character varying(64) NOT NULL,
    realm character varying(3) NOT NULL,
    client_id character varying(64) NOT NULL,
    subject_ref character varying(255) NOT NULL,
    context_ref character varying(21) NOT NULL,
    reason_code character varying(64) NOT NULL,
    payload jsonb NOT NULL,
    occurred_at timestamp with time zone NOT NULL,
    delivery_state_id bigint CONSTRAINT client_sensitive_admission_audit_out_delivery_state_id_not_null NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT client_sensitive_audit_identity CHECK ((((event_type)::text = 'sensitive_admission.closed'::text) AND ((realm)::text = 'APP'::text) AND ((client_id)::text = 'base-app-ww'::text))),
    CONSTRAINT client_sensitive_audit_payload CHECK (((jsonb_typeof(payload) = 'object'::text) AND (payload ? 'admission_ref'::text) AND (jsonb_typeof((payload -> 'admission_ref'::text)) = 'string'::text) AND ((payload - 'admission_ref'::text) = '{}'::jsonb) AND ((payload ->> 'admission_ref'::text) = (context_ref)::text))),
    CONSTRAINT client_sensitive_audit_reason CHECK (((reason_code)::text = ANY (ARRAY[('completed'::character varying)::text, ('expired'::character varying)::text, ('user_cancelled'::character varying)::text])))
);
ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN id SET (pg_attver=57817568);
ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN event_uuid SET (pg_attver=57817568);
ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN event_type SET (pg_attver=57817568);
ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN realm SET (pg_attver=57817568);
ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN client_id SET (pg_attver=57817568);
ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN subject_ref SET (pg_attver=57817568);
ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN context_ref SET (pg_attver=57817568);
ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN reason_code SET (pg_attver=57817568);
ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN payload SET (pg_attver=57817568);
ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN occurred_at SET (pg_attver=57817568);
ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN delivery_state_id SET (pg_attver=57817568);
ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN created_at SET (pg_attver=57817568);
ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN updated_at SET (pg_attver=57817568);


--
-- Name: client_sensitive_admission_audit_outboxes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_sensitive_admission_audit_outboxes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_sensitive_admission_audit_outboxes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_sensitive_admission_audit_outboxes_id_seq OWNED BY public.client_sensitive_admission_audit_outboxes.id;


--
-- Name: client_sensitive_admission_confirmations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_sensitive_admission_confirmations (
    id bigint NOT NULL,
    sensitive_admission_id bigint CONSTRAINT client_sensitive_admission_conf_sensitive_admission_id_not_null NOT NULL,
    confirmed_at timestamp with time zone NOT NULL
);
ALTER TABLE ONLY public.client_sensitive_admission_confirmations ALTER COLUMN id SET (pg_attver=57873120);
ALTER TABLE ONLY public.client_sensitive_admission_confirmations ALTER COLUMN sensitive_admission_id SET (pg_attver=57873120);
ALTER TABLE ONLY public.client_sensitive_admission_confirmations ALTER COLUMN confirmed_at SET (pg_attver=57873120);


--
-- Name: client_sensitive_admission_confirmations_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_sensitive_admission_confirmations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_sensitive_admission_confirmations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_sensitive_admission_confirmations_id_seq OWNED BY public.client_sensitive_admission_confirmations.id;


--
-- Name: client_sensitive_admission_redemptions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_sensitive_admission_redemptions (
    id bigint NOT NULL,
    sensitive_admission_id bigint CONSTRAINT client_sensitive_admission_rede_sensitive_admission_id_not_null NOT NULL,
    auth_ceremony_session_digest character varying(64) CONSTRAINT client_sensitive_admission_auth_ceremony_session_dige_not_null1 NOT NULL,
    ceremony_ref character varying(21) NOT NULL,
    redeemed_at timestamp with time zone NOT NULL,
    continuation_expires_at timestamp with time zone CONSTRAINT client_sensitive_admission_red_continuation_expires_at_not_null NOT NULL,
    CONSTRAINT client_sensitive_redeem_values CHECK ((((auth_ceremony_session_digest)::text ~ '^[0-9a-f]{64}$'::text) AND ((ceremony_ref)::text ~ '^[A-Za-z0-9_-]{21}$'::text) AND (continuation_expires_at > redeemed_at)))
);
ALTER TABLE ONLY public.client_sensitive_admission_redemptions ALTER COLUMN id SET (pg_attver=57888952);
ALTER TABLE ONLY public.client_sensitive_admission_redemptions ALTER COLUMN sensitive_admission_id SET (pg_attver=57888952);
ALTER TABLE ONLY public.client_sensitive_admission_redemptions ALTER COLUMN auth_ceremony_session_digest SET (pg_attver=57888952);
ALTER TABLE ONLY public.client_sensitive_admission_redemptions ALTER COLUMN ceremony_ref SET (pg_attver=57888952);
ALTER TABLE ONLY public.client_sensitive_admission_redemptions ALTER COLUMN redeemed_at SET (pg_attver=57888952);
ALTER TABLE ONLY public.client_sensitive_admission_redemptions ALTER COLUMN continuation_expires_at SET (pg_attver=57888952);


--
-- Name: client_sensitive_admission_redemptions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_sensitive_admission_redemptions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_sensitive_admission_redemptions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_sensitive_admission_redemptions_id_seq OWNED BY public.client_sensitive_admission_redemptions.id;


--
-- Name: client_sensitive_admission_sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_sensitive_admission_sessions (
    id bigint NOT NULL,
    sensitive_admission_id bigint CONSTRAINT client_sensitive_admission_sess_sensitive_admission_id_not_null NOT NULL,
    sid_digest character varying(64) NOT NULL,
    phase character varying(16) NOT NULL,
    status character varying(16) NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT client_sensitive_session_deadline CHECK ((expires_at > created_at)),
    CONSTRAINT client_sensitive_session_state CHECK ((((sid_digest)::text ~ '^[0-9a-f]{64}$'::text) AND ((phase)::text = ANY (ARRAY[('attached'::character varying)::text, ('admitted'::character varying)::text])) AND ((status)::text = ANY (ARRAY[('active'::character varying)::text, ('revoked'::character varying)::text]))))
);
ALTER TABLE ONLY public.client_sensitive_admission_sessions ALTER COLUMN id SET (pg_attver=57909352);
ALTER TABLE ONLY public.client_sensitive_admission_sessions ALTER COLUMN sensitive_admission_id SET (pg_attver=57909352);
ALTER TABLE ONLY public.client_sensitive_admission_sessions ALTER COLUMN sid_digest SET (pg_attver=57909352);
ALTER TABLE ONLY public.client_sensitive_admission_sessions ALTER COLUMN phase SET (pg_attver=57909352);
ALTER TABLE ONLY public.client_sensitive_admission_sessions ALTER COLUMN status SET (pg_attver=57909352);
ALTER TABLE ONLY public.client_sensitive_admission_sessions ALTER COLUMN expires_at SET (pg_attver=57909352);
ALTER TABLE ONLY public.client_sensitive_admission_sessions ALTER COLUMN created_at SET (pg_attver=57909352);
ALTER TABLE ONLY public.client_sensitive_admission_sessions ALTER COLUMN updated_at SET (pg_attver=57909352);


--
-- Name: client_sensitive_admission_sessions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_sensitive_admission_sessions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_sensitive_admission_sessions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_sensitive_admission_sessions_id_seq OWNED BY public.client_sensitive_admission_sessions.id;


--
-- Name: client_sensitive_admissions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_sensitive_admissions (
    id bigint NOT NULL,
    public_ref character varying(21) NOT NULL,
    secret_digest character varying(64) NOT NULL,
    realm character varying(3) NOT NULL,
    client_id character varying(64) NOT NULL,
    actor_subject character varying(255) NOT NULL,
    grant_sid character varying(64) NOT NULL,
    rp_session_ref character varying(64) NOT NULL,
    browser_binding_digest character varying(64) NOT NULL,
    purpose character varying(32) NOT NULL,
    provider character varying(16) NOT NULL,
    event_jti character varying(255) NOT NULL,
    event_auth_time bigint NOT NULL,
    issued_at timestamp with time zone NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    status character varying(16) NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT client_sensitive_admission_deadline CHECK (((expires_at > issued_at) AND (event_auth_time > 0))),
    CONSTRAINT client_sensitive_admission_digests CHECK ((((secret_digest)::text ~ '^[0-9a-f]{64}$'::text) AND ((browser_binding_digest)::text ~ '^[0-9a-f]{64}$'::text))),
    CONSTRAINT client_sensitive_admission_purpose CHECK (((((purpose)::text = 'passkey_registration'::text) AND ((provider)::text = 'none'::text)) OR (((purpose)::text = 'social_link'::text) AND ((provider)::text = ANY (ARRAY[('google'::character varying)::text, ('apple'::character varying)::text]))))),
    CONSTRAINT client_sensitive_admission_realm CHECK ((((realm)::text = 'app'::text) AND ((client_id)::text = 'base-app-ww'::text))),
    CONSTRAINT client_sensitive_admission_references CHECK ((((public_ref)::text ~ '^[A-Za-z0-9_-]{21}$'::text) AND (length((actor_subject)::text) > 0) AND (length((grant_sid)::text) > 0) AND (length((rp_session_ref)::text) > 0) AND (length((event_jti)::text) > 0))),
    CONSTRAINT client_sensitive_admission_status CHECK (((status)::text = ANY (ARRAY[('issued'::character varying)::text, ('attached'::character varying)::text, ('confirmed'::character varying)::text, ('redeemed'::character varying)::text, ('cancelled'::character varying)::text])))
);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN id SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN public_ref SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN secret_digest SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN realm SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN client_id SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN actor_subject SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN grant_sid SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN rp_session_ref SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN browser_binding_digest SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN purpose SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN provider SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN event_jti SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN event_auth_time SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN issued_at SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN expires_at SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN status SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN created_at SET (pg_attver=57931792);
ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN updated_at SET (pg_attver=57931792);


--
-- Name: client_sensitive_admissions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_sensitive_admissions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_sensitive_admissions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_sensitive_admissions_id_seq OWNED BY public.client_sensitive_admissions.id;


--
-- Name: client_session_limit_resolution_states; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_session_limit_resolution_states (
    id bigint NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.client_session_limit_resolution_states ALTER COLUMN id SET (pg_attver=57983992);
ALTER TABLE ONLY public.client_session_limit_resolution_states ALTER COLUMN created_at SET (pg_attver=57983992);
ALTER TABLE ONLY public.client_session_limit_resolution_states ALTER COLUMN updated_at SET (pg_attver=57983992);


--
-- Name: client_session_limit_resolution_states_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_session_limit_resolution_states_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_session_limit_resolution_states_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_session_limit_resolution_states_id_seq OWNED BY public.client_session_limit_resolution_states.id;


--
-- Name: client_session_limit_resolution_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_session_limit_resolution_transactions (
    id bigint NOT NULL,
    challenge_digest character varying CONSTRAINT client_session_limit_resolution_trans_challenge_digest_not_null NOT NULL,
    actor_ref character varying NOT NULL,
    oidc_authorization_transaction_id bigint,
    selected_session_ref character varying,
    expires_at timestamp(6) with time zone CONSTRAINT client_session_limit_resolution_transaction_expires_at_not_null NOT NULL,
    selected_at timestamp(6) with time zone,
    resolved_at timestamp(6) with time zone,
    cancelled_at timestamp(6) with time zone,
    consumed_at timestamp(6) with time zone,
    finalized_at timestamp(6) with time zone,
    audit_context jsonb DEFAULT '{}'::jsonb CONSTRAINT client_session_limit_resolution_transact_audit_context_not_null NOT NULL,
    created_at timestamp(6) with time zone CONSTRAINT client_session_limit_resolution_transaction_created_at_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT client_session_limit_resolution_transaction_updated_at_not_null NOT NULL,
    state_id bigint NOT NULL,
    sign_in_flow_id bigint CONSTRAINT client_session_limit_resolution_transa_sign_in_flow_id_not_null NOT NULL,
    browser_binding_digest character varying CONSTRAINT client_session_limit_resolution_browser_binding_digest_not_null NOT NULL,
    started_at timestamp(6) with time zone CONSTRAINT client_session_limit_resolution_transaction_started_at_not_null NOT NULL,
    expired_at timestamp(6) with time zone,
    discard_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp without time zone CONSTRAINT client_session_limit_resolution_transaction_discard_at_not_null NOT NULL,
    purge_eligible_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp without time zone CONSTRAINT client_session_limit_resolution_tran_purge_eligible_at_not_null NOT NULL,
    waiting_slot smallint,
    CONSTRAINT chk_client_resolution_state_timestamps CHECK ((((state_id = 10) AND (selected_at IS NULL) AND (resolved_at IS NULL) AND (cancelled_at IS NULL) AND (expired_at IS NULL)) OR ((state_id = 20) AND (selected_at IS NOT NULL) AND (resolved_at IS NULL) AND (cancelled_at IS NULL) AND (expired_at IS NULL)) OR ((state_id = 100) AND (resolved_at IS NOT NULL) AND (cancelled_at IS NULL) AND (expired_at IS NULL)) OR ((state_id = 910) AND (expired_at IS NOT NULL) AND (resolved_at IS NULL) AND (cancelled_at IS NULL)) OR ((state_id = 920) AND (cancelled_at IS NOT NULL) AND (resolved_at IS NULL) AND (expired_at IS NULL)))),
    CONSTRAINT chk_client_resolution_waiting_slot_state CHECK ((((state_id = ANY (ARRAY[(10)::bigint, (20)::bigint])) AND (waiting_slot IS NOT NULL) AND (waiting_slot = 1)) OR ((state_id = ANY (ARRAY[(100)::bigint, (910)::bigint, (920)::bigint])) AND (waiting_slot IS NULL))))
);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN id SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN challenge_digest SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN actor_ref SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN oidc_authorization_transaction_id SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN selected_session_ref SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN expires_at SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN selected_at SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN resolved_at SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN cancelled_at SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN consumed_at SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN finalized_at SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN audit_context SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN created_at SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN updated_at SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN state_id SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN sign_in_flow_id SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN browser_binding_digest SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN started_at SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN expired_at SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN discard_at SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN purge_eligible_at SET (pg_attver=57996024);
ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN waiting_slot SET (pg_attver=57996024);


--
-- Name: client_session_limit_resolution_transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_session_limit_resolution_transactions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_session_limit_resolution_transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_session_limit_resolution_transactions_id_seq OWNED BY public.client_session_limit_resolution_transactions.id;


--
-- Name: client_sign_in_flow_states; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_sign_in_flow_states (
    id bigint CONSTRAINT client_sign_in_cycle_statuses_id_not_null NOT NULL
);
ALTER TABLE ONLY public.client_sign_in_flow_states ALTER COLUMN id SET (pg_attver=58043360);


--
-- Name: client_sign_in_flow_states_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_sign_in_flow_states_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_sign_in_flow_states_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_sign_in_flow_states_id_seq OWNED BY public.client_sign_in_flow_states.id;


--
-- Name: client_sign_in_flows; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_sign_in_flows (
    id bigint CONSTRAINT app_sign_in_sequence_tickets_id_not_null NOT NULL,
    public_id character varying(21) CONSTRAINT app_sign_in_sequence_tickets_public_id_not_null NOT NULL,
    principal_id bigint,
    token_id bigint,
    return_to text,
    nonce_digest character varying CONSTRAINT app_sign_in_sequence_tickets_nonce_digest_not_null NOT NULL,
    issued_at timestamp(6) with time zone CONSTRAINT app_sign_in_sequence_tickets_issued_at_not_null NOT NULL,
    expires_at timestamp(6) with time zone CONSTRAINT app_sign_in_sequence_tickets_expires_at_not_null NOT NULL,
    completed_at timestamp(6) with time zone,
    discard_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp with time zone CONSTRAINT app_sign_in_sequence_tickets_discarded_at_not_null NOT NULL,
    purge_eligible_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp with time zone CONSTRAINT app_sign_in_sequence_tickets_purged_at_not_null NOT NULL,
    created_at timestamp(6) with time zone CONSTRAINT app_sign_in_sequence_tickets_created_at_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT app_sign_in_sequence_tickets_updated_at_not_null NOT NULL,
    state_id bigint DEFAULT 10 CONSTRAINT app_sign_in_cycles_status_id_not_null NOT NULL,
    selected_region_id bigint,
    selected_persona_id bigint,
    selector_completed_at timestamp(6) with time zone,
    session_issued_at timestamp(6) with time zone,
    result_digest character varying(64),
    result_generation integer DEFAULT 0 NOT NULL,
    result_expires_at timestamp(6) with time zone,
    base_finalized_at timestamp(6) with time zone,
    authentication_method character varying,
    authentication_event_at timestamp(6) with time zone,
    authentication_context character varying,
    auth_admission_binding_id bigint,
    entry_method character varying DEFAULT 'legacy'::character varying NOT NULL,
    step character varying DEFAULT 'legacy'::character varying NOT NULL,
    step_version integer DEFAULT 0 NOT NULL,
    CONSTRAINT chk_app_sign_in_sequence_tickets_lifetime_order CHECK ((issued_at < expires_at)),
    CONSTRAINT chk_app_sign_in_sequence_tickets_retention_order CHECK ((discard_at <= purge_eligible_at)),
    CONSTRAINT chk_client_sign_in_flow_auth_phase CHECK (((step_version >= 0) AND (((auth_admission_binding_id IS NULL) AND ((entry_method)::text = 'legacy'::text) AND ((step)::text = 'legacy'::text) AND (step_version = 0)) OR ((auth_admission_binding_id IS NOT NULL) AND ((entry_method)::text <> 'legacy'::text) AND ((step)::text <> 'legacy'::text))))),
    CONSTRAINT chk_client_sign_in_flows_pid CHECK ((char_length((public_id)::text) = 21)),
    CONSTRAINT chk_client_sign_in_flows_state_completed_at CHECK (((state_id = 100) = (completed_at IS NOT NULL))),
    CONSTRAINT client_local_authentication_context_valid CHECK (((authentication_context IS NULL) OR ((authentication_context)::text = ANY (ARRAY[('normal'::character varying)::text, ('standby'::character varying)::text])))),
    CONSTRAINT client_sign_in_flows_authentication_evidence_valid CHECK ((((authentication_method IS NULL) AND (authentication_event_at IS NULL)) OR (((authentication_method)::text = ANY (ARRAY[('email'::character varying)::text, ('telephone'::character varying)::text, ('secret'::character varying)::text, ('passkey'::character varying)::text, ('totp'::character varying)::text, ('google'::character varying)::text, ('apple'::character varying)::text, ('entra'::character varying)::text])) AND (authentication_event_at IS NOT NULL) AND (principal_id IS NOT NULL)))),
    CONSTRAINT client_sign_in_flows_base_finalization_valid CHECK (((base_finalized_at IS NULL) OR ((token_id IS NOT NULL) AND (result_digest IS NOT NULL)))),
    CONSTRAINT client_sign_in_flows_evidence_complete CHECK (((authentication_event_at IS NULL) OR (authentication_method IS NOT NULL))),
    CONSTRAINT client_sign_in_flows_result_complete CHECK (((result_generation = 0) OR ((result_digest IS NOT NULL) AND (result_expires_at IS NOT NULL) AND (authentication_event_at IS NOT NULL)))),
    CONSTRAINT client_sign_in_flows_result_delivery_valid CHECK ((((result_digest IS NULL) AND (result_expires_at IS NULL) AND (result_generation = 0)) OR ((length((result_digest)::text) = 64) AND (result_expires_at IS NOT NULL) AND (result_generation > 0) AND (authentication_event_at IS NOT NULL)))),
    CONSTRAINT client_sign_in_flows_result_generation_valid CHECK ((result_generation >= 0))
);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN id SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN public_id SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN principal_id SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN token_id SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN return_to SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN nonce_digest SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN issued_at SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN expires_at SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN completed_at SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN discard_at SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN purge_eligible_at SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN created_at SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN updated_at SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN state_id SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN selected_region_id SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN selected_persona_id SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN selector_completed_at SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN session_issued_at SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN result_digest SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN result_generation SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN result_expires_at SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN base_finalized_at SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN authentication_method SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN authentication_event_at SET (pg_attver=58052808);
ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN authentication_context SET (pg_attver=58052808);


--
-- Name: client_sign_in_flows_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_sign_in_flows_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_sign_in_flows_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_sign_in_flows_id_seq OWNED BY public.client_sign_in_flows.id;


--
-- Name: client_sign_up_flow_cleanup_statuses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_sign_up_flow_cleanup_statuses (
    id bigint CONSTRAINT client_sign_up_cycle_cleanup_statuses_id_not_null NOT NULL
);
ALTER TABLE ONLY public.client_sign_up_flow_cleanup_statuses ALTER COLUMN id SET (pg_attver=58120544);


--
-- Name: client_sign_up_flow_cleanup_statuses_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_sign_up_flow_cleanup_statuses_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_sign_up_flow_cleanup_statuses_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_sign_up_flow_cleanup_statuses_id_seq OWNED BY public.client_sign_up_flow_cleanup_statuses.id;


--
-- Name: client_sign_up_flow_statuses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_sign_up_flow_statuses (
    id bigint CONSTRAINT client_sign_up_cycle_statuses_id_not_null NOT NULL
);
ALTER TABLE ONLY public.client_sign_up_flow_statuses ALTER COLUMN id SET (pg_attver=58130072);


--
-- Name: client_sign_up_flow_statuses_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_sign_up_flow_statuses_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_sign_up_flow_statuses_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_sign_up_flow_statuses_id_seq OWNED BY public.client_sign_up_flow_statuses.id;


--
-- Name: client_sign_up_flows; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_sign_up_flows (
    id bigint CONSTRAINT app_sign_up_sequence_tickets_id_not_null NOT NULL,
    public_id character varying(21) CONSTRAINT app_sign_up_sequence_tickets_public_id_not_null NOT NULL,
    principal_id bigint,
    token_id bigint,
    state character varying CONSTRAINT app_sign_up_sequence_tickets_state_not_null NOT NULL,
    step character varying CONSTRAINT app_sign_up_sequence_tickets_step_not_null NOT NULL,
    return_to text,
    nonce_digest character varying CONSTRAINT app_sign_up_sequence_tickets_nonce_digest_not_null NOT NULL,
    issued_at timestamp(6) with time zone CONSTRAINT app_sign_up_sequence_tickets_issued_at_not_null NOT NULL,
    expires_at timestamp(6) with time zone CONSTRAINT app_sign_up_sequence_tickets_expires_at_not_null NOT NULL,
    completed_at timestamp(6) with time zone,
    discard_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp with time zone CONSTRAINT app_sign_up_sequence_tickets_discarded_at_not_null NOT NULL,
    purge_eligible_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp with time zone CONSTRAINT app_sign_up_sequence_tickets_purged_at_not_null NOT NULL,
    created_at timestamp(6) with time zone CONSTRAINT app_sign_up_sequence_tickets_created_at_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT app_sign_up_sequence_tickets_updated_at_not_null NOT NULL,
    status_id bigint DEFAULT 10 CONSTRAINT app_sign_up_cycles_status_id_not_null NOT NULL,
    entry_method character varying NOT NULL,
    pending_contact_type character varying,
    pending_contact_id bigint,
    social_provider character varying,
    completed_requirements jsonb DEFAULT '{}'::jsonb CONSTRAINT app_sign_up_cycles_completed_requirements_not_null NOT NULL,
    failed_at timestamp(6) with time zone,
    cancelled_at timestamp(6) with time zone,
    checkpoint_version integer DEFAULT 0 CONSTRAINT client_sign_up_cycles_checkpoint_version_not_null NOT NULL,
    cleanup_attempted_at timestamp(6) with time zone,
    cleanup_completed_at timestamp(6) with time zone,
    cleanup_error_code character varying,
    pending_passkey_registration_id bigint,
    cleanup_attempts_count integer DEFAULT 0 CONSTRAINT client_sign_up_cycles_cleanup_attempts_count_not_null NOT NULL,
    cleanup_status_id bigint DEFAULT 10 CONSTRAINT client_sign_up_cycles_cleanup_status_id_not_null NOT NULL,
    result_digest character varying(64),
    result_generation integer DEFAULT 0 NOT NULL,
    result_expires_at timestamp(6) with time zone,
    base_finalized_at timestamp(6) with time zone,
    authentication_method character varying,
    authentication_event_at timestamp(6) with time zone,
    auth_admission_binding_id bigint NOT NULL,
    CONSTRAINT chk_app_sign_up_sequence_tickets_lifetime_order CHECK ((issued_at < expires_at)),
    CONSTRAINT chk_app_sign_up_sequence_tickets_retention_order CHECK ((discard_at <= purge_eligible_at)),
    CONSTRAINT chk_client_sign_up_flows_pid CHECK ((char_length((public_id)::text) = 21)),
    CONSTRAINT client_sign_up_flows_authentication_evidence_valid CHECK ((((authentication_method IS NULL) AND (authentication_event_at IS NULL)) OR (((authentication_method)::text = ANY (ARRAY[('email'::character varying)::text, ('telephone'::character varying)::text, ('secret'::character varying)::text, ('passkey'::character varying)::text, ('totp'::character varying)::text, ('google'::character varying)::text, ('apple'::character varying)::text, ('entra'::character varying)::text])) AND (authentication_event_at IS NOT NULL) AND (principal_id IS NOT NULL)))),
    CONSTRAINT client_sign_up_flows_base_finalization_valid CHECK (((base_finalized_at IS NULL) OR ((token_id IS NOT NULL) AND (result_digest IS NOT NULL)))),
    CONSTRAINT client_sign_up_flows_evidence_complete CHECK (((authentication_event_at IS NULL) OR (authentication_method IS NOT NULL))),
    CONSTRAINT client_sign_up_flows_result_complete CHECK (((result_generation = 0) OR ((result_digest IS NOT NULL) AND (result_expires_at IS NOT NULL) AND (authentication_event_at IS NOT NULL)))),
    CONSTRAINT client_sign_up_flows_result_delivery_valid CHECK ((((result_digest IS NULL) AND (result_expires_at IS NULL) AND (result_generation = 0)) OR ((length((result_digest)::text) = 64) AND (result_expires_at IS NOT NULL) AND (result_generation > 0) AND (authentication_event_at IS NOT NULL)))),
    CONSTRAINT client_sign_up_flows_result_generation_valid CHECK ((result_generation >= 0))
);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN id SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN public_id SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN principal_id SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN token_id SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN state SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN step SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN return_to SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN nonce_digest SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN issued_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN expires_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN completed_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN discard_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN purge_eligible_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN created_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN updated_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN status_id SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN entry_method SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN pending_contact_type SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN pending_contact_id SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN social_provider SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN completed_requirements SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN failed_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN cancelled_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN checkpoint_version SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN cleanup_attempted_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN cleanup_completed_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN cleanup_error_code SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN pending_passkey_registration_id SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN cleanup_attempts_count SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN cleanup_status_id SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN result_digest SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN result_generation SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN result_expires_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN base_finalized_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN authentication_method SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN authentication_event_at SET (pg_attver=58139528);
ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN auth_admission_binding_id SET (pg_attver=58139528);


--
-- Name: client_sign_up_flows_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_sign_up_flows_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_sign_up_flows_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_sign_up_flows_id_seq OWNED BY public.client_sign_up_flows.id;


--
-- Name: client_social_ceremony_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_social_ceremony_transactions (
    id bigint NOT NULL,
    transaction_id character varying NOT NULL,
    surface character varying NOT NULL,
    actor_ref character varying NOT NULL,
    session_ref character varying NOT NULL,
    operation character varying NOT NULL,
    provider character varying NOT NULL,
    resource_ref character varying,
    return_to character varying,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    grant_jti character varying NOT NULL,
    result_jti character varying,
    provider_subject_ref character varying,
    provider_subject_digest character varying,
    expires_at timestamp(6) with time zone NOT NULL,
    consumed_at timestamp(6) with time zone,
    lock_version bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN id SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN transaction_id SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN surface SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN actor_ref SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN session_ref SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN operation SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN provider SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN resource_ref SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN return_to SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN status SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN grant_jti SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN result_jti SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN provider_subject_ref SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN provider_subject_digest SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN expires_at SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN consumed_at SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN lock_version SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN created_at SET (pg_attver=58218320);
ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN updated_at SET (pg_attver=58218320);


--
-- Name: client_social_ceremony_transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_social_ceremony_transactions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_social_ceremony_transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_social_ceremony_transactions_id_seq OWNED BY public.client_social_ceremony_transactions.id;


--
-- Name: client_step_up_audit_outbox_attempts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_step_up_audit_outbox_attempts (
    id bigint NOT NULL,
    outbox_id bigint NOT NULL,
    attempt_number integer NOT NULL,
    attempted_at timestamp(6) with time zone NOT NULL,
    outcome character varying(16) NOT NULL,
    failure_code character varying(64) NOT NULL,
    CONSTRAINT chk_client_step_up_attempt_failure_codes CHECK (((failure_code)::text = ANY (ARRAY[('none'::character varying)::text, ('chronicle_unavailable'::character varying)::text, ('retention_policy_missing'::character varying)::text, ('event_identity_conflict'::character varying)::text, ('chronicle_record_invalid'::character varying)::text, ('delivery_failed'::character varying)::text]))),
    CONSTRAINT chk_client_step_up_audit_attempt_failure CHECK ((length((failure_code)::text) > 0)),
    CONSTRAINT chk_client_step_up_audit_attempt_number CHECK ((attempt_number > 0)),
    CONSTRAINT chk_client_step_up_audit_attempt_outcome CHECK (((outcome)::text = ANY (ARRAY[('delivered'::character varying)::text, ('failed'::character varying)::text]))),
    CONSTRAINT chk_client_step_up_delivered_failure_none CHECK ((((outcome)::text <> 'delivered'::text) OR ((failure_code)::text = 'none'::text)))
);
ALTER TABLE ONLY public.client_step_up_audit_outbox_attempts ALTER COLUMN id SET (pg_attver=58252456);
ALTER TABLE ONLY public.client_step_up_audit_outbox_attempts ALTER COLUMN outbox_id SET (pg_attver=58252456);
ALTER TABLE ONLY public.client_step_up_audit_outbox_attempts ALTER COLUMN attempt_number SET (pg_attver=58252456);
ALTER TABLE ONLY public.client_step_up_audit_outbox_attempts ALTER COLUMN attempted_at SET (pg_attver=58252456);
ALTER TABLE ONLY public.client_step_up_audit_outbox_attempts ALTER COLUMN outcome SET (pg_attver=58252456);
ALTER TABLE ONLY public.client_step_up_audit_outbox_attempts ALTER COLUMN failure_code SET (pg_attver=58252456);


--
-- Name: client_step_up_audit_outbox_attempts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_step_up_audit_outbox_attempts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_step_up_audit_outbox_attempts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_step_up_audit_outbox_attempts_id_seq OWNED BY public.client_step_up_audit_outbox_attempts.id;


--
-- Name: client_step_up_audit_outbox_delivery_states; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_step_up_audit_outbox_delivery_states (
    id bigint NOT NULL
);
ALTER TABLE ONLY public.client_step_up_audit_outbox_delivery_states ALTER COLUMN id SET (pg_attver=58278104);


--
-- Name: client_step_up_audit_outbox_delivery_states_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_step_up_audit_outbox_delivery_states_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_step_up_audit_outbox_delivery_states_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_step_up_audit_outbox_delivery_states_id_seq OWNED BY public.client_step_up_audit_outbox_delivery_states.id;


--
-- Name: client_step_up_audit_outboxes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_step_up_audit_outboxes (
    id bigint NOT NULL,
    event_uuid uuid NOT NULL,
    event_type character varying(64) NOT NULL,
    realm character varying(3) NOT NULL,
    client_id character varying NOT NULL,
    subject_ref character varying(255) NOT NULL,
    context_ref character varying(21) NOT NULL,
    reason_code character varying(64) NOT NULL,
    payload jsonb NOT NULL,
    occurred_at timestamp(6) with time zone NOT NULL,
    delivery_state_id bigint NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    session_id_digest character varying(64),
    CONSTRAINT chk_client_step_up_audit_event CHECK (((event_type)::text = ANY (ARRAY[('step_up.requested'::character varying)::text, ('step_up.committed'::character varying)::text, ('step_up.installed'::character varying)::text, ('step_up.cancelled'::character varying)::text, ('step_up.expired'::character varying)::text, ('step_up.failed'::character varying)::text, ('step_up.refused'::character varying)::text, ('step_up.indeterminate'::character varying)::text, ('step_up.attempt_rejected'::character varying)::text]))),
    CONSTRAINT chk_client_step_up_audit_payload CHECK (((jsonb_typeof(payload) = 'object'::text) AND ((((event_type)::text = 'step_up.requested'::text) AND (payload ?& ARRAY['rp_state_ref'::text, 'return_target_kind'::text]) AND ((payload - ARRAY['rp_state_ref'::text, 'return_target_kind'::text]) = '{}'::jsonb)) OR (((event_type)::text = 'step_up.committed'::text) AND (payload ?& ARRAY['op_context_ref'::text, 'grant_ref'::text, 'verified_method'::text, 'auth_time'::text]) AND ((payload - ARRAY['op_context_ref'::text, 'grant_ref'::text, 'verified_method'::text, 'auth_time'::text]) = '{}'::jsonb)) OR (((event_type)::text = 'step_up.installed'::text) AND (payload ?& ARRAY['rp_state_ref'::text, 'grant_ref'::text, 'installed_generation'::text]) AND ((payload - ARRAY['rp_state_ref'::text, 'grant_ref'::text, 'installed_generation'::text]) = '{}'::jsonb)) OR (((event_type)::text = ANY (ARRAY[('step_up.cancelled'::character varying)::text, ('step_up.expired'::character varying)::text])) AND ((payload ? 'op_context_ref'::text) <> (payload ? 'rp_state_ref'::text)) AND ((payload - ARRAY['op_context_ref'::text, 'rp_state_ref'::text]) = '{}'::jsonb)) OR (((event_type)::text = 'step_up.failed'::text) AND (payload ?& ARRAY['op_context_ref'::text, 'failure_code'::text]) AND ((payload - ARRAY['op_context_ref'::text, 'failure_code'::text]) = '{}'::jsonb)) OR (((event_type)::text = ANY (ARRAY[('step_up.refused'::character varying)::text, ('step_up.indeterminate'::character varying)::text])) AND (payload ?& ARRAY['rp_state_ref'::text, 'failure_code'::text]) AND ((payload - ARRAY['rp_state_ref'::text, 'failure_code'::text]) = '{}'::jsonb)) OR (((event_type)::text = 'step_up.attempt_rejected'::text) AND (payload ?& ARRAY['context_ref'::text, 'rejection_code'::text]) AND ((payload - ARRAY['context_ref'::text, 'rejection_code'::text]) = '{}'::jsonb))))),
    CONSTRAINT chk_client_step_up_audit_payload_codes CHECK (((((event_type)::text <> 'step_up.failed'::text) OR (COALESCE((payload ->> 'failure_code'::text), ''::text) = ANY (ARRAY['binding_mismatch'::text, 'expectation_mismatch'::text, 'policy_refused'::text, 'unsatisfiable_class'::text]))) AND (((event_type)::text <> ALL (ARRAY[('step_up.refused'::character varying)::text, ('step_up.indeterminate'::character varying)::text])) OR (COALESCE((payload ->> 'failure_code'::text), ''::text) = ANY (ARRAY['op_error'::text, 'generation_superseded'::text, 'session_invalid'::text, 'exchange_timeout'::text, 'dispatch_deadline_passed'::text]))) AND (((event_type)::text <> 'step_up.attempt_rejected'::text) OR (COALESCE((payload ->> 'rejection_code'::text), ''::text) = ANY (ARRAY['foreign_browser'::text, 'state_mismatch'::text, 'duplicate_callback'::text]))))),
    CONSTRAINT chk_client_step_up_audit_realm CHECK (((realm)::text = 'APP'::text)),
    CONSTRAINT chk_client_step_up_audit_reason CHECK ((length((reason_code)::text) > 0)),
    CONSTRAINT chk_client_step_up_audit_reason_codes CHECK (((reason_code)::text = ANY (ARRAY[('requested'::character varying)::text, ('dispatch_started'::character varying)::text, ('completed'::character varying)::text, ('user_cancelled'::character varying)::text, ('expired'::character varying)::text, ('binding_mismatch'::character varying)::text, ('expectation_mismatch'::character varying)::text, ('policy_refused'::character varying)::text, ('unsatisfiable_class'::character varying)::text, ('op_error'::character varying)::text, ('generation_superseded'::character varying)::text, ('session_invalid'::character varying)::text, ('exchange_timeout'::character varying)::text, ('dispatch_deadline_passed'::character varying)::text, ('foreign_browser'::character varying)::text, ('state_mismatch'::character varying)::text, ('duplicate_callback'::character varying)::text])))
);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN id SET (pg_attver=58287800);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN event_uuid SET (pg_attver=58287800);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN event_type SET (pg_attver=58287800);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN realm SET (pg_attver=58287800);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN client_id SET (pg_attver=58287800);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN subject_ref SET (pg_attver=58287800);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN context_ref SET (pg_attver=58287800);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN reason_code SET (pg_attver=58287800);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN payload SET (pg_attver=58287800);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN occurred_at SET (pg_attver=58287800);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN delivery_state_id SET (pg_attver=58287800);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN created_at SET (pg_attver=58287800);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN updated_at SET (pg_attver=58287800);


--
-- Name: client_step_up_audit_outboxes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_step_up_audit_outboxes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_step_up_audit_outboxes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_step_up_audit_outboxes_id_seq OWNED BY public.client_step_up_audit_outboxes.id;


--
-- Name: client_step_up_ceremony_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_step_up_ceremony_transactions (
    id bigint NOT NULL,
    transaction_id character varying NOT NULL,
    surface character varying NOT NULL,
    actor_ref character varying NOT NULL,
    session_ref character varying NOT NULL,
    required_scope character varying NOT NULL,
    required_aal character varying NOT NULL,
    allowed_methods text NOT NULL,
    resource_ref character varying,
    return_to character varying,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    grant_jti character varying NOT NULL,
    result_jti character varying,
    method character varying,
    aal character varying,
    verified_at timestamp(6) with time zone,
    expires_at timestamp(6) with time zone NOT NULL,
    consumed_at timestamp(6) with time zone,
    lock_version bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    phishing_resistant_required boolean DEFAULT false CONSTRAINT client_step_up_ceremony_tra_phishing_resistant_require_not_null NOT NULL,
    phishing_resistant boolean DEFAULT false CONSTRAINT client_step_up_ceremony_transaction_phishing_resistant_not_null NOT NULL,
    purpose character varying DEFAULT 'step_up'::character varying NOT NULL,
    result_digest character varying(64),
    result_generation integer DEFAULT 0 NOT NULL,
    result_expires_at timestamp(6) with time zone,
    canceled_at timestamp(6) with time zone,
    revoked_at timestamp(6) with time zone,
    verified_credential_ref character varying,
    step_up_required boolean DEFAULT true NOT NULL,
    user_verification_required boolean DEFAULT false CONSTRAINT client_step_up_ceremony_tra_user_verification_required_not_null NOT NULL,
    full_reauthentication_required boolean DEFAULT false CONSTRAINT client_step_up_ceremony_tra_full_reauthentication_requ_not_null NOT NULL,
    audience character varying NOT NULL,
    token_binding character varying NOT NULL,
    require_session_binding boolean DEFAULT true CONSTRAINT client_step_up_ceremony_transa_require_session_binding_not_null NOT NULL,
    tenant_ref character varying,
    user_verified boolean DEFAULT false NOT NULL,
    cancellation_handoff_digest character varying(64),
    cancellation_handoff_ref uuid,
    cancellation_handoff_ciphertext text,
    evidence_state_id bigint DEFAULT 10 NOT NULL,
    CONSTRAINT ck_client_ceremony_evidence_lifecycle CHECK (((((status)::text <> 'pending'::text) OR (evidence_state_id = 10)) AND (((status)::text <> ALL (ARRAY[('verified'::character varying)::text, ('consumed'::character varying)::text])) OR (evidence_state_id = 20)))),
    CONSTRAINT ck_client_ceremony_evidence_state CHECK (((evidence_state_id <> 10) OR (user_verified = false))),
    CONSTRAINT client_step_up_cancellation_handoff_pair CHECK ((((cancellation_handoff_ref IS NULL) AND (cancellation_handoff_ciphertext IS NULL)) OR ((cancellation_handoff_ref IS NOT NULL) AND (cancellation_handoff_ciphertext IS NOT NULL)))),
    CONSTRAINT client_step_up_cancellation_handoff_valid CHECK (((cancellation_handoff_digest IS NULL) OR ((cancellation_handoff_digest)::text ~ '^[0-9a-f]{64}$'::text))),
    CONSTRAINT client_step_up_purpose_valid CHECK (((purpose)::text = ANY (ARRAY[('step_up'::character varying)::text, ('reauthentication'::character varying)::text, ('bootstrap'::character varying)::text, ('credential_registration'::character varying)::text, ('credential_change'::character varying)::text]))),
    CONSTRAINT client_step_up_result_valid CHECK (((result_generation >= 0) AND (((result_digest IS NULL) AND (result_expires_at IS NULL) AND (result_generation = 0)) OR ((result_digest IS NOT NULL) AND ((result_digest)::text ~ '^[0-9a-f]{64}$'::text) AND (result_expires_at IS NOT NULL) AND (result_generation > 0) AND (verified_at IS NOT NULL))))),
    CONSTRAINT client_step_up_status_valid CHECK (((status)::text = ANY (ARRAY[('pending'::character varying)::text, ('verified'::character varying)::text, ('consumed'::character varying)::text, ('canceled'::character varying)::text, ('expired'::character varying)::text, ('revoked'::character varying)::text]))),
    CONSTRAINT client_step_up_terminal_valid CHECK ((((canceled_at IS NULL) OR ((status)::text = 'canceled'::text)) AND ((revoked_at IS NULL) OR ((status)::text = 'revoked'::text)) AND (((status)::text <> 'revoked'::text) OR (revoked_at IS NOT NULL)) AND (((status)::text <> 'verified'::text) OR ((verified_at IS NOT NULL) AND (method IS NOT NULL) AND (aal IS NOT NULL))))),
    CONSTRAINT client_step_up_verified_credential_present CHECK ((((status)::text <> 'verified'::text) OR (((purpose)::text = ANY (ARRAY[('bootstrap'::character varying)::text, ('credential_registration'::character varying)::text])) AND (verified_credential_ref IS NULL) AND ((aal)::text = 'none'::text) AND ((required_aal)::text = 'none'::text) AND (phishing_resistant IS FALSE) AND (phishing_resistant_required IS FALSE) AND ((method)::text = ANY (ARRAY[('passkey'::character varying)::text, ('totp'::character varying)::text]))) OR (((purpose)::text <> ALL (ARRAY[('bootstrap'::character varying)::text, ('credential_registration'::character varying)::text])) AND (verified_credential_ref IS NOT NULL) AND (length((verified_credential_ref)::text) > 0))))
);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN id SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN transaction_id SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN surface SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN actor_ref SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN session_ref SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN required_scope SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN required_aal SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN allowed_methods SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN resource_ref SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN return_to SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN status SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN grant_jti SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN result_jti SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN method SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN aal SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN verified_at SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN expires_at SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN consumed_at SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN lock_version SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN created_at SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN updated_at SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN phishing_resistant_required SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN phishing_resistant SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN purpose SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN result_digest SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN result_generation SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN result_expires_at SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN canceled_at SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN revoked_at SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN verified_credential_ref SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN step_up_required SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN user_verification_required SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN full_reauthentication_required SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN audience SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN token_binding SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN require_session_binding SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN tenant_ref SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN user_verified SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN cancellation_handoff_digest SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN cancellation_handoff_ref SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN cancellation_handoff_ciphertext SET (pg_attver=58330896);
ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN evidence_state_id SET (pg_attver=58330896);


--
-- Name: client_step_up_ceremony_transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_step_up_ceremony_transactions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_step_up_ceremony_transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_step_up_ceremony_transactions_id_seq OWNED BY public.client_step_up_ceremony_transactions.id;


--
-- Name: client_step_up_commits; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_step_up_commits (
    id bigint NOT NULL,
    grant_id bigint NOT NULL,
    root_token_id bigint NOT NULL,
    context_ref character varying(21) NOT NULL,
    verified_method character varying(16) NOT NULL,
    committed_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT chk_client_step_up_commits_method CHECK (((verified_method)::text = ANY (ARRAY[('passkey'::character varying)::text, ('totp'::character varying)::text, ('email_otp'::character varying)::text])))
);
ALTER TABLE ONLY public.client_step_up_commits ALTER COLUMN id SET (pg_attver=58427024);
ALTER TABLE ONLY public.client_step_up_commits ALTER COLUMN grant_id SET (pg_attver=58427024);
ALTER TABLE ONLY public.client_step_up_commits ALTER COLUMN root_token_id SET (pg_attver=58427024);
ALTER TABLE ONLY public.client_step_up_commits ALTER COLUMN context_ref SET (pg_attver=58427024);
ALTER TABLE ONLY public.client_step_up_commits ALTER COLUMN verified_method SET (pg_attver=58427024);
ALTER TABLE ONLY public.client_step_up_commits ALTER COLUMN committed_at SET (pg_attver=58427024);


--
-- Name: client_step_up_commits_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_step_up_commits_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_step_up_commits_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_step_up_commits_id_seq OWNED BY public.client_step_up_commits.id;


--
-- Name: client_step_up_context_states; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_step_up_context_states (
    id bigint NOT NULL
);
ALTER TABLE ONLY public.client_step_up_context_states ALTER COLUMN id SET (pg_attver=58446032);


--
-- Name: client_step_up_context_states_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_step_up_context_states_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_step_up_context_states_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_step_up_context_states_id_seq OWNED BY public.client_step_up_context_states.id;


--
-- Name: client_step_up_context_transitions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_step_up_context_transitions (
    id bigint NOT NULL,
    owner_id bigint NOT NULL,
    from_state_id bigint NOT NULL,
    to_state_id bigint NOT NULL,
    reason_code character varying(64) NOT NULL,
    occurred_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT chk_client_step_up_transition_reason CHECK (((reason_code)::text = ANY (ARRAY[('requested'::character varying)::text, ('dispatch_started'::character varying)::text, ('completed'::character varying)::text, ('user_cancelled'::character varying)::text, ('expired'::character varying)::text, ('binding_mismatch'::character varying)::text, ('expectation_mismatch'::character varying)::text, ('policy_refused'::character varying)::text, ('unsatisfiable_class'::character varying)::text, ('op_error'::character varying)::text, ('generation_superseded'::character varying)::text, ('session_invalid'::character varying)::text, ('exchange_timeout'::character varying)::text, ('dispatch_deadline_passed'::character varying)::text, ('foreign_browser'::character varying)::text, ('state_mismatch'::character varying)::text, ('duplicate_callback'::character varying)::text])))
);
ALTER TABLE ONLY public.client_step_up_context_transitions ALTER COLUMN id SET (pg_attver=58455496);
ALTER TABLE ONLY public.client_step_up_context_transitions ALTER COLUMN owner_id SET (pg_attver=58455496);
ALTER TABLE ONLY public.client_step_up_context_transitions ALTER COLUMN from_state_id SET (pg_attver=58455496);
ALTER TABLE ONLY public.client_step_up_context_transitions ALTER COLUMN to_state_id SET (pg_attver=58455496);
ALTER TABLE ONLY public.client_step_up_context_transitions ALTER COLUMN reason_code SET (pg_attver=58455496);
ALTER TABLE ONLY public.client_step_up_context_transitions ALTER COLUMN occurred_at SET (pg_attver=58455496);


--
-- Name: client_step_up_context_transitions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_step_up_context_transitions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_step_up_context_transitions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_step_up_context_transitions_id_seq OWNED BY public.client_step_up_context_transitions.id;


--
-- Name: client_step_up_contexts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_step_up_contexts (
    id bigint NOT NULL,
    public_id character varying(21) NOT NULL,
    oidc_authorization_transaction_id bigint CONSTRAINT client_step_up_contexts_oidc_authorization_transaction_not_null NOT NULL,
    grant_id bigint NOT NULL,
    bound_subject character varying(255) NOT NULL,
    requested_acr character varying(255) NOT NULL,
    state_id bigint NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    lock_version integer DEFAULT 0 NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT chk_client_step_up_contexts_acr CHECK (((requested_acr)::text = 'https://visa.umaxica.app/acr/reauthentication'::text)),
    CONSTRAINT client_step_up_contexts_public_id_length CHECK ((char_length((public_id)::text) = 21))
);
ALTER TABLE ONLY public.client_step_up_contexts ALTER COLUMN id SET (pg_attver=58473888);
ALTER TABLE ONLY public.client_step_up_contexts ALTER COLUMN public_id SET (pg_attver=58473888);
ALTER TABLE ONLY public.client_step_up_contexts ALTER COLUMN oidc_authorization_transaction_id SET (pg_attver=58473888);
ALTER TABLE ONLY public.client_step_up_contexts ALTER COLUMN grant_id SET (pg_attver=58473888);
ALTER TABLE ONLY public.client_step_up_contexts ALTER COLUMN bound_subject SET (pg_attver=58473888);
ALTER TABLE ONLY public.client_step_up_contexts ALTER COLUMN requested_acr SET (pg_attver=58473888);
ALTER TABLE ONLY public.client_step_up_contexts ALTER COLUMN state_id SET (pg_attver=58473888);
ALTER TABLE ONLY public.client_step_up_contexts ALTER COLUMN expires_at SET (pg_attver=58473888);
ALTER TABLE ONLY public.client_step_up_contexts ALTER COLUMN lock_version SET (pg_attver=58473888);
ALTER TABLE ONLY public.client_step_up_contexts ALTER COLUMN created_at SET (pg_attver=58473888);
ALTER TABLE ONLY public.client_step_up_contexts ALTER COLUMN updated_at SET (pg_attver=58473888);


--
-- Name: client_step_up_contexts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_step_up_contexts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_step_up_contexts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_step_up_contexts_id_seq OWNED BY public.client_step_up_contexts.id;


--
-- Name: client_step_up_evidence_states; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_step_up_evidence_states (
    id bigint NOT NULL,
    CONSTRAINT ck_client_step_up_evidence_states_ids CHECK ((id = ANY (ARRAY[(10)::bigint, (20)::bigint])))
);
ALTER TABLE ONLY public.client_step_up_evidence_states ALTER COLUMN id SET (pg_attver=58506104);


--
-- Name: client_step_up_evidence_states_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_step_up_evidence_states_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_step_up_evidence_states_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_step_up_evidence_states_id_seq OWNED BY public.client_step_up_evidence_states.id;


--
-- Name: client_step_up_sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_step_up_sessions (
    id bigint CONSTRAINT user_reauth_sessions_id_not_null NOT NULL,
    attempt_count integer DEFAULT 0 CONSTRAINT user_reauth_sessions_attempt_count_not_null NOT NULL,
    created_at timestamp(6) with time zone CONSTRAINT user_reauth_sessions_created_at_not_null NOT NULL,
    discard_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp with time zone CONSTRAINT user_reauth_sessions_discarded_at_not_null NOT NULL,
    method character varying,
    purge_eligible_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp with time zone CONSTRAINT user_reauth_sessions_purged_at_not_null NOT NULL,
    return_to text CONSTRAINT user_reauth_sessions_return_to_not_null NOT NULL,
    scope character varying CONSTRAINT user_reauth_sessions_scope_not_null NOT NULL,
    status character varying CONSTRAINT user_reauth_sessions_status_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT user_reauth_sessions_updated_at_not_null NOT NULL,
    user_token_id bigint CONSTRAINT user_reauth_sessions_user_token_id_not_null NOT NULL,
    verified_at timestamp(6) with time zone,
    step_up_ceremony_transaction_ref character varying,
    passkey_challenge text,
    passkey_challenge_ref character varying,
    passkey_rp_id character varying,
    passkey_origin character varying,
    passkey_challenge_expires_at timestamp(6) with time zone,
    passkey_challenge_consumed_at timestamp(6) with time zone,
    email_credential_ref character varying,
    email_code_digest character varying(64),
    email_code_generation integer DEFAULT 0 NOT NULL,
    email_code_issued_at timestamp(6) with time zone,
    email_code_expires_at timestamp(6) with time zone,
    email_code_consumed_at timestamp(6) with time zone,
    email_delivery_state character varying,
    CONSTRAINT chk_client_step_up_sessions_attempt_count CHECK ((attempt_count >= 0)),
    CONSTRAINT chk_user_step_up_sessions_retention_order CHECK ((discard_at <= purge_eligible_at)),
    CONSTRAINT client_step_up_challenge_bound CHECK (((passkey_challenge IS NULL) OR ((step_up_ceremony_transaction_ref IS NOT NULL) AND (passkey_challenge_ref IS NOT NULL) AND (passkey_rp_id IS NOT NULL) AND (passkey_origin IS NOT NULL) AND (passkey_challenge_expires_at IS NOT NULL) AND (passkey_challenge_expires_at <= discard_at)))),
    CONSTRAINT client_step_up_email_generation_valid CHECK ((((email_code_generation = 0) AND (email_credential_ref IS NULL) AND (email_code_digest IS NULL) AND (email_code_issued_at IS NULL) AND (email_code_expires_at IS NULL) AND (email_code_consumed_at IS NULL) AND (email_delivery_state IS NULL)) OR ((email_code_generation > 0) AND (email_credential_ref IS NOT NULL) AND (length((email_credential_ref)::text) > 0) AND (email_code_digest IS NOT NULL) AND ((email_code_digest)::text ~ '^[0-9a-f]{64}$'::text) AND (email_code_issued_at IS NOT NULL) AND (email_code_expires_at IS NOT NULL) AND (email_code_expires_at > email_code_issued_at) AND (email_code_expires_at <= (email_code_issued_at + '00:10:00'::interval)) AND (email_delivery_state IS NOT NULL) AND ((email_delivery_state)::text = ANY (ARRAY[('pending'::character varying)::text, ('delivered'::character varying)::text, ('failed'::character varying)::text])) AND ((email_code_consumed_at IS NULL) OR (((email_delivery_state)::text = 'delivered'::text) AND (email_code_consumed_at >= email_code_issued_at) AND (email_code_consumed_at < email_code_expires_at))))))
);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN id SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN attempt_count SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN created_at SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN discard_at SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN method SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN purge_eligible_at SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN return_to SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN scope SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN status SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN updated_at SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN user_token_id SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN verified_at SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN step_up_ceremony_transaction_ref SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN passkey_challenge SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN passkey_challenge_ref SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN passkey_rp_id SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN passkey_origin SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN passkey_challenge_expires_at SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN passkey_challenge_consumed_at SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN email_credential_ref SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN email_code_digest SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN email_code_generation SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN email_code_issued_at SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN email_code_expires_at SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN email_code_consumed_at SET (pg_attver=58517760);
ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN email_delivery_state SET (pg_attver=58517760);


--
-- Name: client_step_up_sessions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_step_up_sessions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_step_up_sessions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_step_up_sessions_id_seq OWNED BY public.client_step_up_sessions.id;


--
-- Name: client_telephone_ceremony_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_telephone_ceremony_transactions (
    id bigint NOT NULL,
    transaction_id character varying NOT NULL,
    surface character varying NOT NULL,
    actor_ref character varying NOT NULL,
    session_ref character varying NOT NULL,
    operation character varying NOT NULL,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    grant_jti character varying NOT NULL,
    result_jti character varying,
    telephone_candidate_ref character varying,
    normalized_number_digest character varying,
    expires_at timestamp(6) with time zone NOT NULL,
    consumed_at timestamp(6) with time zone,
    lock_version bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    purpose character varying,
    otp_generation uuid,
    otp_verifier character varying,
    otp_expires_at timestamp(6) with time zone,
    otp_consumed_at timestamp(6) with time zone,
    otp_cancelled_at timestamp(6) with time zone,
    otp_receipt_verifier character varying,
    otp_result_expires_at timestamp(6) with time zone,
    CONSTRAINT client_telephone_ceremony_transactions_otp_material CHECK (((otp_verifier IS NULL) OR ((purpose IS NOT NULL) AND (otp_generation IS NOT NULL) AND (otp_expires_at IS NOT NULL)))),
    CONSTRAINT client_telephone_ceremony_transactions_otp_purpose CHECK (((purpose IS NULL) OR ((purpose)::text = ANY (ARRAY[('sign_up'::character varying)::text, ('sign_in'::character varying)::text, ('recovery'::character varying)::text, ('withdrawal'::character varying)::text, ('credential_registration'::character varying)::text])))),
    CONSTRAINT client_telephone_otp_proof_shape CHECK (((otp_generation IS NULL) OR (((purpose IS NOT NULL) AND ((actor_ref)::text <> ''::text) AND ((session_ref)::text <> ''::text) AND (telephone_candidate_ref IS NOT NULL) AND ((telephone_candidate_ref)::text <> ''::text) AND ((normalized_number_digest IS NULL) OR ((normalized_number_digest)::text ~ '^[0-9a-f]{64}$'::text)) AND (otp_expires_at IS NOT NULL) AND isfinite(otp_expires_at) AND isfinite(expires_at) AND (((otp_consumed_at IS NULL) AND (otp_cancelled_at IS NULL) AND (otp_verifier IS NOT NULL) AND ((otp_verifier)::text ~ '^[0-9a-f]{64}$'::text) AND (otp_receipt_verifier IS NULL) AND (otp_result_expires_at IS NULL)) OR ((otp_consumed_at IS NOT NULL) AND isfinite(otp_consumed_at) AND (otp_consumed_at < otp_expires_at) AND (otp_cancelled_at IS NULL) AND (otp_verifier IS NULL) AND (otp_receipt_verifier IS NOT NULL) AND (otp_result_expires_at IS NOT NULL)) OR ((otp_cancelled_at IS NOT NULL) AND isfinite(otp_cancelled_at) AND (otp_consumed_at IS NULL) AND (otp_verifier IS NULL) AND (otp_receipt_verifier IS NULL) AND (otp_result_expires_at IS NULL)))) IS TRUE))),
    CONSTRAINT client_telephone_otp_receipt_bounds CHECK ((((otp_receipt_verifier IS NULL) AND (otp_result_expires_at IS NULL)) OR ((otp_receipt_verifier IS NOT NULL) AND ((otp_receipt_verifier)::text ~ '^[0-9a-f]{64}$'::text) AND (otp_consumed_at IS NOT NULL) AND (otp_cancelled_at IS NULL) AND (otp_verifier IS NULL) AND (otp_result_expires_at IS NOT NULL) AND isfinite(otp_result_expires_at) AND (otp_result_expires_at > otp_consumed_at) AND (otp_result_expires_at <= (otp_consumed_at + '00:01:00'::interval)) AND (otp_result_expires_at <= expires_at))))
);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN id SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN transaction_id SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN surface SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN actor_ref SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN session_ref SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN operation SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN status SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN grant_jti SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN result_jti SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN telephone_candidate_ref SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN normalized_number_digest SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN expires_at SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN consumed_at SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN lock_version SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN created_at SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN updated_at SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN purpose SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN otp_generation SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN otp_verifier SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN otp_expires_at SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN otp_consumed_at SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN otp_cancelled_at SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN otp_receipt_verifier SET (pg_attver=58569888);
ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN otp_result_expires_at SET (pg_attver=58569888);


--
-- Name: client_telephone_ceremony_transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_telephone_ceremony_transactions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_telephone_ceremony_transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_telephone_ceremony_transactions_id_seq OWNED BY public.client_telephone_ceremony_transactions.id;


--
-- Name: client_token_binding_methods; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_token_binding_methods (
    id bigint CONSTRAINT user_token_binding_methods_id_not_null NOT NULL
);
ALTER TABLE ONLY public.client_token_binding_methods ALTER COLUMN id SET (pg_attver=58620352);


--
-- Name: client_token_binding_methods_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_token_binding_methods_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_token_binding_methods_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_token_binding_methods_id_seq OWNED BY public.client_token_binding_methods.id;


--
-- Name: client_token_dbsc_challenges; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_token_dbsc_challenges (
    token_id bigint NOT NULL,
    purpose text NOT NULL,
    challenge text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    CONSTRAINT client_dbsc_challenge_purpose CHECK ((purpose = ANY (ARRAY['registration'::text, 'renewal'::text])))
);


--
-- Name: client_token_dbsc_credentials; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_token_dbsc_credentials (
    token_id bigint NOT NULL,
    secret_digest bytea NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    CONSTRAINT client_dbsc_secret_digest_length CHECK ((octet_length(secret_digest) = 48))
);



--
-- Name: client_token_dbsc_statuses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_token_dbsc_statuses (
    id bigint CONSTRAINT user_token_dbsc_statuses_id_not_null NOT NULL
);
ALTER TABLE ONLY public.client_token_dbsc_statuses ALTER COLUMN id SET (pg_attver=58630520);


--
-- Name: client_token_dbsc_statuses_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_token_dbsc_statuses_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_token_dbsc_statuses_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_token_dbsc_statuses_id_seq OWNED BY public.client_token_dbsc_statuses.id;


--
-- Name: client_token_kinds; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_token_kinds (
    id bigint CONSTRAINT user_token_kinds_id_not_null NOT NULL
);
ALTER TABLE ONLY public.client_token_kinds ALTER COLUMN id SET (pg_attver=58644768);


--
-- Name: client_token_kinds_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_token_kinds_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_token_kinds_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_token_kinds_id_seq OWNED BY public.client_token_kinds.id;


--
-- Name: client_token_statuses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_token_statuses (
    id bigint CONSTRAINT user_token_statuses_id_not_null NOT NULL
);
ALTER TABLE ONLY public.client_token_statuses ALTER COLUMN id SET (pg_attver=58654168);


--
-- Name: client_token_statuses_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_token_statuses_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_token_statuses_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_token_statuses_id_seq OWNED BY public.client_token_statuses.id;


--
-- Name: client_tokens; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_tokens (
    id bigint CONSTRAINT user_tokens_id_not_null NOT NULL,
    created_at timestamp(6) with time zone CONSTRAINT user_tokens_created_at_not_null NOT NULL,
    dbsc_challenge text,
    dbsc_challenge_issued_at timestamp(6) with time zone,
    dbsc_public_key jsonb,
    dbsc_session_id character varying,
    purge_eligible_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp with time zone CONSTRAINT user_tokens_deletable_at_not_null NOT NULL,
    last_step_up_at timestamp(6) with time zone,
    last_step_up_scope character varying,
    last_used_at timestamp(6) with time zone,
    public_id character varying(21) DEFAULT ''::character varying CONSTRAINT user_tokens_public_id_not_null NOT NULL,
    refresh_token_digest bytea,
    refresh_token_family_id character varying,
    refresh_token_generation integer DEFAULT 0 CONSTRAINT user_tokens_refresh_token_generation_not_null NOT NULL,
    rotated_at timestamp(6) with time zone,
    updated_at timestamp(6) with time zone CONSTRAINT user_tokens_updated_at_not_null NOT NULL,
    user_token_binding_method_id bigint DEFAULT 0 CONSTRAINT user_tokens_user_token_binding_method_id_not_null NOT NULL,
    user_token_dbsc_status_id bigint DEFAULT 0 CONSTRAINT user_tokens_user_token_dbsc_status_id_not_null NOT NULL,
    user_token_kind_id bigint DEFAULT 11 CONSTRAINT user_tokens_user_token_kind_id_not_null NOT NULL,
    user_token_status_id bigint DEFAULT 1 CONSTRAINT user_tokens_user_token_status_id_not_null NOT NULL,
    dpop_jkt character varying,
    discard_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp with time zone CONSTRAINT user_tokens_discarded_at_not_null NOT NULL,
    oidc_connection_id bigint,
    oidc_client_id character varying(64),
    oidc_scope character varying,
    oidc_sid uuid DEFAULT gen_random_uuid(),
    oidc_jti uuid DEFAULT gen_random_uuid(),
    device_session_id bigint NOT NULL,
    last_step_up_aal character varying,
    last_step_up_method character varying,
    last_step_up_purpose character varying,
    last_step_up_audience character varying,
    last_step_up_session_public_id character varying,
    selected_account_public_id character varying,
    selected_collective_public_id character varying,
    selected_collective_unit_public_id character varying,
    selected_avatar_public_id character varying,
    selected_at timestamp(6) with time zone,
    established_authentication_method character varying,
    last_step_up_phishing_resistant boolean DEFAULT false NOT NULL,
    authentication_event_at timestamp(6) with time zone,
    root_login_established_at timestamp with time zone,
    last_step_up_user_verified boolean DEFAULT false NOT NULL,
    last_step_up_credential_ref character varying,
    last_step_up_full_reauthentication boolean DEFAULT false NOT NULL,
    last_step_up_resource_ref character varying,
    last_step_up_tenant_ref character varying,
    authentication_epoch bigint NOT NULL,
    evidence_state_id bigint DEFAULT 10 NOT NULL,
    subject_public_id character varying(255) NOT NULL,
    CONSTRAINT chk_client_tokens_authentication_epoch CHECK ((authentication_epoch >= 0)),
    CONSTRAINT chk_client_tokens_established_authentication_method CHECK (((established_authentication_method IS NULL) OR ((established_authentication_method)::text = ANY (ARRAY[('email'::character varying)::text, ('telephone'::character varying)::text, ('secret'::character varying)::text, ('passkey'::character varying)::text, ('totp'::character varying)::text, ('google'::character varying)::text, ('apple'::character varying)::text])))),
    CONSTRAINT chk_client_tokens_pid CHECK ((char_length((public_id)::text) = 21)),
    CONSTRAINT chk_user_tokens_kind_id_positive CHECK ((user_token_kind_id >= 0)),
    CONSTRAINT chk_user_tokens_status_id_positive CHECK ((user_token_status_id >= 0)),
    CONSTRAINT ck_client_token_evidence_state CHECK (((evidence_state_id <> 10) OR ((last_step_up_user_verified = false) AND (last_step_up_full_reauthentication = false))))
);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN created_at SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN dbsc_challenge SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN dbsc_challenge_issued_at SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN dbsc_public_key SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN dbsc_session_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN purge_eligible_at SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_step_up_at SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_step_up_scope SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_used_at SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN public_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN refresh_token_digest SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN refresh_token_family_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN refresh_token_generation SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN rotated_at SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN updated_at SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN user_token_binding_method_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN user_token_dbsc_status_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN user_token_kind_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN user_token_status_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN dpop_jkt SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN discard_at SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN oidc_connection_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN oidc_client_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN oidc_scope SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN oidc_sid SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN oidc_jti SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN device_session_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_step_up_aal SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_step_up_method SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_step_up_purpose SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_step_up_audience SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_step_up_session_public_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN selected_account_public_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN selected_collective_public_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN selected_collective_unit_public_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN selected_avatar_public_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN selected_at SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN established_authentication_method SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_step_up_phishing_resistant SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN authentication_event_at SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN root_login_established_at SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_step_up_user_verified SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_step_up_credential_ref SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_step_up_full_reauthentication SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_step_up_resource_ref SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN last_step_up_tenant_ref SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN authentication_epoch SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN evidence_state_id SET (pg_attver=58663576);
ALTER TABLE ONLY public.client_tokens ALTER COLUMN subject_public_id SET (pg_attver=58663576);


--
-- Name: client_tokens_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_tokens_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_tokens_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_tokens_id_seq OWNED BY public.client_tokens.id;


--
-- Name: client_totp_ceremony_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_totp_ceremony_transactions (
    id bigint NOT NULL,
    transaction_id character varying NOT NULL,
    surface character varying NOT NULL,
    actor_ref character varying NOT NULL,
    session_ref character varying NOT NULL,
    operation character varying NOT NULL,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    grant_jti character varying NOT NULL,
    result_jti character varying,
    credential_candidate_ref character varying,
    credential_candidate_digest character varying,
    expires_at timestamp(6) with time zone NOT NULL,
    consumed_at timestamp(6) with time zone,
    lock_version bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    step_up_ceremony_transaction_ref character varying
);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN id SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN transaction_id SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN surface SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN actor_ref SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN session_ref SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN operation SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN status SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN grant_jti SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN result_jti SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN credential_candidate_ref SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN credential_candidate_digest SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN expires_at SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN consumed_at SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN lock_version SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN created_at SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN updated_at SET (pg_attver=58745424);
ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN step_up_ceremony_transaction_ref SET (pg_attver=58745424);


--
-- Name: client_totp_ceremony_transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_totp_ceremony_transactions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_totp_ceremony_transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_totp_ceremony_transactions_id_seq OWNED BY public.client_totp_ceremony_transactions.id;


--
-- Name: client_verifications; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_verifications (
    id bigint CONSTRAINT user_verifications_id_not_null NOT NULL,
    created_at timestamp(6) with time zone CONSTRAINT user_verifications_created_at_not_null NOT NULL,
    last_used_at timestamp(6) with time zone,
    token_digest character varying CONSTRAINT user_verifications_token_digest_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT user_verifications_updated_at_not_null NOT NULL,
    user_token_id bigint CONSTRAINT user_verifications_user_token_id_not_null NOT NULL,
    discard_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp with time zone CONSTRAINT user_verifications_discarded_at_not_null NOT NULL,
    purge_eligible_at timestamp(6) with time zone DEFAULT 'infinity'::timestamp with time zone CONSTRAINT user_verifications_purged_at_not_null NOT NULL,
    CONSTRAINT chk_user_verifications_retention_order CHECK ((discard_at <= purge_eligible_at))
);
ALTER TABLE ONLY public.client_verifications ALTER COLUMN id SET (pg_attver=58782280);
ALTER TABLE ONLY public.client_verifications ALTER COLUMN created_at SET (pg_attver=58782280);
ALTER TABLE ONLY public.client_verifications ALTER COLUMN last_used_at SET (pg_attver=58782280);
ALTER TABLE ONLY public.client_verifications ALTER COLUMN token_digest SET (pg_attver=58782280);
ALTER TABLE ONLY public.client_verifications ALTER COLUMN updated_at SET (pg_attver=58782280);
ALTER TABLE ONLY public.client_verifications ALTER COLUMN user_token_id SET (pg_attver=58782280);
ALTER TABLE ONLY public.client_verifications ALTER COLUMN discard_at SET (pg_attver=58782280);
ALTER TABLE ONLY public.client_verifications ALTER COLUMN purge_eligible_at SET (pg_attver=58782280);


--
-- Name: client_verifications_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_verifications_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_verifications_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_verifications_id_seq OWNED BY public.client_verifications.id;


--
-- Name: client_visa_bootstrap_tickets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_visa_bootstrap_tickets (
    parent_digest bytea NOT NULL,
    ticket_digest bytea NOT NULL,
    cookie_digest bytea NOT NULL,
    issued_at timestamp(6) with time zone NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    status character varying(8) NOT NULL,
    CONSTRAINT chk_client_visa_bootstrap_tickets_digests CHECK (((octet_length(parent_digest) = 32) AND (octet_length(ticket_digest) = 32) AND (octet_length(cookie_digest) = 32))),
    CONSTRAINT chk_client_visa_bootstrap_tickets_lifecycle CHECK (((issued_at < expires_at) AND ((status)::text = ANY ((ARRAY['issued'::character varying, 'spent'::character varying])::text[]))))
);
ALTER TABLE ONLY public.client_visa_bootstrap_tickets ALTER COLUMN parent_digest SET (pg_attver=1813359672);
ALTER TABLE ONLY public.client_visa_bootstrap_tickets ALTER COLUMN ticket_digest SET (pg_attver=1813359672);
ALTER TABLE ONLY public.client_visa_bootstrap_tickets ALTER COLUMN cookie_digest SET (pg_attver=1813359672);
ALTER TABLE ONLY public.client_visa_bootstrap_tickets ALTER COLUMN issued_at SET (pg_attver=1813359672);
ALTER TABLE ONLY public.client_visa_bootstrap_tickets ALTER COLUMN expires_at SET (pg_attver=1813359672);
ALTER TABLE ONLY public.client_visa_bootstrap_tickets ALTER COLUMN status SET (pg_attver=1813359672);


--
-- Name: client_visa_sensitive_admissions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_visa_sensitive_admissions (
    id bigint NOT NULL,
    public_ref character varying(21) NOT NULL,
    oidc_authorization_transaction_id bigint CONSTRAINT client_visa_sensitive_admis_oidc_authorization_transac_not_null NOT NULL,
    step_up_ceremony_transaction_id bigint CONSTRAINT client_visa_sensitive_admis_step_up_ceremony_transacti_not_null NOT NULL,
    auth_admission_binding_id bigint CONSTRAINT client_visa_sensitive_admiss_auth_admission_binding_id_not_null NOT NULL,
    realm character varying(3) NOT NULL,
    client_id character varying(64) NOT NULL,
    actor_subject character varying(255) NOT NULL,
    grant_sid character varying(64) NOT NULL,
    rp_session_ref character varying(64) NOT NULL,
    rp_session_expires_at timestamp with time zone NOT NULL,
    browser_binding_digest character varying(64) CONSTRAINT client_visa_sensitive_admission_browser_binding_digest_not_null NOT NULL,
    purpose character varying(32) NOT NULL,
    provider character varying(16) NOT NULL,
    event_jti character varying(255) NOT NULL,
    event_auth_time bigint NOT NULL,
    event_acr character varying(64) NOT NULL,
    event_amr jsonb NOT NULL,
    status character varying(24) NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT client_visa_admission_purpose CHECK ((((purpose)::text = 'passkey_registration'::text) AND ((provider)::text = 'none'::text))),
    CONSTRAINT client_visa_admission_realm CHECK ((((realm)::text = 'app'::text) AND ((client_id)::text = 'base-app-ww'::text))),
    CONSTRAINT client_visa_admission_status CHECK (((status)::text = ANY (ARRAY[('issued'::character varying)::text, ('browser_confirmed'::character varying)::text, ('source_committed'::character varying)::text, ('refused'::character varying)::text, ('cancelled'::character varying)::text]))),
    CONSTRAINT client_visa_admission_values CHECK ((((public_ref)::text ~ '^[A-Za-z0-9_-]{21}$'::text) AND (event_auth_time > 0) AND ((event_acr)::text <> ''::text) AND ((browser_binding_digest)::text ~ '^[0-9a-f]{64}$'::text) AND (jsonb_typeof(event_amr) = 'array'::text) AND (jsonb_array_length(event_amr) > 0) AND (expires_at > created_at) AND (expires_at <= rp_session_expires_at)))
);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN id SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN public_ref SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN oidc_authorization_transaction_id SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN step_up_ceremony_transaction_id SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN auth_admission_binding_id SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN realm SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN client_id SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN actor_subject SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN grant_sid SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN rp_session_ref SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN rp_session_expires_at SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN browser_binding_digest SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN purpose SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN provider SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN event_jti SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN event_auth_time SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN event_acr SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN event_amr SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN status SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN expires_at SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN created_at SET (pg_attver=58810408);
ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN updated_at SET (pg_attver=58810408);


--
-- Name: client_visa_sensitive_admissions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_visa_sensitive_admissions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_visa_sensitive_admissions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_visa_sensitive_admissions_id_seq OWNED BY public.client_visa_sensitive_admissions.id;


--
-- Name: client_visa_social_link_admissions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_visa_social_link_admissions (
    id bigint NOT NULL,
    public_ref character varying(21) NOT NULL,
    oidc_authorization_transaction_id bigint CONSTRAINT client_visa_social_link_adm_oidc_authorization_transac_not_null NOT NULL,
    social_ceremony_transaction_id bigint CONSTRAINT client_visa_social_link_adm_social_ceremony_transactio_not_null NOT NULL,
    step_up_ceremony_transaction_id bigint CONSTRAINT client_visa_social_link_adm_step_up_ceremony_transacti_not_null NOT NULL,
    auth_admission_binding_id bigint CONSTRAINT client_visa_social_link_admi_auth_admission_binding_id_not_null NOT NULL,
    realm character varying(3) NOT NULL,
    client_id character varying(64) NOT NULL,
    actor_subject character varying(255) NOT NULL,
    grant_sid character varying(64) NOT NULL,
    rp_session_ref character varying(64) NOT NULL,
    rp_session_expires_at timestamp with time zone CONSTRAINT client_visa_social_link_admissio_rp_session_expires_at_not_null NOT NULL,
    browser_binding_digest character varying(64) CONSTRAINT client_visa_social_link_admissi_browser_binding_digest_not_null NOT NULL,
    purpose character varying(32) NOT NULL,
    provider character varying(16) NOT NULL,
    event_jti character varying(255) NOT NULL,
    event_auth_time bigint NOT NULL,
    event_acr character varying(64) NOT NULL,
    event_amr jsonb NOT NULL,
    status character varying(24) NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT client_visa_social_admission_purpose CHECK ((((purpose)::text = 'social_link'::text) AND ((provider)::text = ANY (ARRAY[('google'::character varying)::text, ('apple'::character varying)::text])))),
    CONSTRAINT client_visa_social_admission_realm CHECK ((((realm)::text = 'app'::text) AND ((client_id)::text = 'base-app-ww'::text))),
    CONSTRAINT client_visa_social_admission_status CHECK (((status)::text = ANY (ARRAY[('issued'::character varying)::text, ('browser_confirmed'::character varying)::text, ('source_committed'::character varying)::text, ('refused'::character varying)::text, ('cancelled'::character varying)::text]))),
    CONSTRAINT client_visa_social_admission_values CHECK ((((public_ref)::text ~ '^[A-Za-z0-9_-]{21}$'::text) AND (event_auth_time > 0) AND ((event_acr)::text <> ''::text) AND ((browser_binding_digest)::text ~ '^[0-9a-f]{64}$'::text) AND (jsonb_typeof(event_amr) = 'array'::text) AND (jsonb_array_length(event_amr) > 0) AND (expires_at > created_at) AND (expires_at <= rp_session_expires_at)))
);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN id SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN public_ref SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN oidc_authorization_transaction_id SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN social_ceremony_transaction_id SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN step_up_ceremony_transaction_id SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN auth_admission_binding_id SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN realm SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN client_id SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN actor_subject SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN grant_sid SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN rp_session_ref SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN rp_session_expires_at SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN browser_binding_digest SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN purpose SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN provider SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN event_jti SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN event_auth_time SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN event_acr SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN event_amr SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN status SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN expires_at SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN created_at SET (pg_attver=58865056);
ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN updated_at SET (pg_attver=58865056);


--
-- Name: client_visa_social_link_admissions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_visa_social_link_admissions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_visa_social_link_admissions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_visa_social_link_admissions_id_seq OWNED BY public.client_visa_social_link_admissions.id;


--
-- Name: identity_passkey_ceremony_candidates; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.identity_passkey_ceremony_candidates (
    id bigint NOT NULL,
    ref character varying NOT NULL,
    digest character varying NOT NULL,
    surface character varying NOT NULL,
    actor_ref character varying NOT NULL,
    session_ref character varying NOT NULL,
    step_up_ceremony_transaction_ref character varying CONSTRAINT identity_passkey_ceremony_c_step_up_ceremony_transacti_not_null NOT NULL,
    webauthn_id character varying NOT NULL,
    public_key text NOT NULL,
    sign_count bigint DEFAULT 0 NOT NULL,
    description character varying NOT NULL,
    transports jsonb DEFAULT '[]'::jsonb NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    consumed_at timestamp with time zone,
    lock_version bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT chk_identity_passkey_candidates_sign_count CHECK ((sign_count >= 0))
);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN id SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN ref SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN digest SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN surface SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN actor_ref SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN session_ref SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN step_up_ceremony_transaction_ref SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN webauthn_id SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN public_key SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN sign_count SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN description SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN transports SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN metadata SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN expires_at SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN consumed_at SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN lock_version SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN created_at SET (pg_attver=58931840);
ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN updated_at SET (pg_attver=58931840);


--
-- Name: identity_passkey_ceremony_candidates_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.identity_passkey_ceremony_candidates_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: identity_passkey_ceremony_candidates_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.identity_passkey_ceremony_candidates_id_seq OWNED BY public.identity_passkey_ceremony_candidates.id;


--
-- Name: identity_secret_credential_ceremony_candidates; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.identity_secret_credential_ceremony_candidates (
    id bigint NOT NULL,
    ref character varying NOT NULL,
    digest character varying NOT NULL,
    surface character varying NOT NULL,
    actor_ref character varying CONSTRAINT identity_secret_credential_ceremony_candidat_actor_ref_not_null NOT NULL,
    session_ref character varying CONSTRAINT identity_secret_credential_ceremony_candid_session_ref_not_null NOT NULL,
    transaction_id character varying CONSTRAINT identity_secret_credential_ceremony_can_transaction_id_not_null NOT NULL,
    operation character varying CONSTRAINT identity_secret_credential_ceremony_candidat_operation_not_null NOT NULL,
    password_digest text CONSTRAINT identity_secret_credential_ceremony_ca_password_digest_not_null NOT NULL,
    name character varying NOT NULL,
    enabled boolean NOT NULL,
    expires_at timestamp(6) with time zone CONSTRAINT identity_secret_credential_ceremony_candida_expires_at_not_null NOT NULL,
    consumed_at timestamp(6) with time zone,
    lock_version bigint DEFAULT 0 CONSTRAINT identity_secret_credential_ceremony_candi_lock_version_not_null NOT NULL,
    created_at timestamp(6) with time zone CONSTRAINT identity_secret_credential_ceremony_candida_created_at_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT identity_secret_credential_ceremony_candida_updated_at_not_null NOT NULL
);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN id SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN ref SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN digest SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN surface SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN actor_ref SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN session_ref SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN transaction_id SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN operation SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN password_digest SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN name SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN enabled SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN expires_at SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN consumed_at SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN lock_version SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN created_at SET (pg_attver=58973424);
ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN updated_at SET (pg_attver=58973424);


--
-- Name: identity_secret_credential_ceremony_candidates_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.identity_secret_credential_ceremony_candidates_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: identity_secret_credential_ceremony_candidates_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.identity_secret_credential_ceremony_candidates_id_seq OWNED BY public.identity_secret_credential_ceremony_candidates.id;


--
-- Name: identity_social_ceremony_candidates; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.identity_social_ceremony_candidates (
    id bigint NOT NULL,
    ref character varying NOT NULL,
    digest character varying NOT NULL,
    surface character varying NOT NULL,
    actor_ref character varying NOT NULL,
    session_ref character varying NOT NULL,
    transaction_id character varying NOT NULL,
    operation character varying NOT NULL,
    provider character varying NOT NULL,
    auth_hash text NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    consumed_at timestamp(6) with time zone,
    lock_version bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN id SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN ref SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN digest SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN surface SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN actor_ref SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN session_ref SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN transaction_id SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN operation SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN provider SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN auth_hash SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN expires_at SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN consumed_at SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN lock_version SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN created_at SET (pg_attver=59008168);
ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN updated_at SET (pg_attver=59008168);


--
-- Name: identity_social_ceremony_candidates_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.identity_social_ceremony_candidates_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: identity_social_ceremony_candidates_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.identity_social_ceremony_candidates_id_seq OWNED BY public.identity_social_ceremony_candidates.id;


--
-- Name: identity_totp_ceremony_candidates; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.identity_totp_ceremony_candidates (
    id bigint NOT NULL,
    ref character varying NOT NULL,
    digest character varying NOT NULL,
    surface character varying NOT NULL,
    actor_ref character varying NOT NULL,
    session_ref character varying NOT NULL,
    private_key text NOT NULL,
    title character varying,
    last_otp_at timestamp(6) with time zone,
    expires_at timestamp(6) with time zone NOT NULL,
    consumed_at timestamp(6) with time zone,
    lock_version bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    step_up_ceremony_transaction_ref character varying,
    CONSTRAINT totp_candidate_pending_authority CHECK (((last_otp_at IS NOT NULL) OR (step_up_ceremony_transaction_ref IS NOT NULL)))
);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN id SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN ref SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN digest SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN surface SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN actor_ref SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN session_ref SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN private_key SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN title SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN last_otp_at SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN expires_at SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN consumed_at SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN lock_version SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN created_at SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN updated_at SET (pg_attver=59046832);
ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN step_up_ceremony_transaction_ref SET (pg_attver=59046832);


--
-- Name: identity_totp_ceremony_candidates_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.identity_totp_ceremony_candidates_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: identity_totp_ceremony_candidates_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.identity_totp_ceremony_candidates_id_seq OWNED BY public.identity_totp_ceremony_candidates.id;


--
-- Name: logout_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.logout_transactions (
    id bigint NOT NULL,
    public_id character varying NOT NULL,
    token_digest bytea NOT NULL,
    issuer character varying NOT NULL,
    audience character varying NOT NULL,
    purpose character varying NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    consumed_at timestamp(6) with time zone,
    revoked_at timestamp(6) with time zone,
    failed_at timestamp(6) with time zone,
    failure_code character varying,
    lock_version integer DEFAULT 0 NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT logout_transactions_public_id_max_length CHECK ((char_length((public_id)::text) <= 25))
);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN id SET (pg_attver=59079064);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN public_id SET (pg_attver=59079064);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN token_digest SET (pg_attver=59079064);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN issuer SET (pg_attver=59079064);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN audience SET (pg_attver=59079064);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN purpose SET (pg_attver=59079064);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN expires_at SET (pg_attver=59079064);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN consumed_at SET (pg_attver=59079064);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN revoked_at SET (pg_attver=59079064);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN failed_at SET (pg_attver=59079064);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN failure_code SET (pg_attver=59079064);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN lock_version SET (pg_attver=59079064);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN created_at SET (pg_attver=59079064);
ALTER TABLE ONLY public.logout_transactions ALTER COLUMN updated_at SET (pg_attver=59079064);


--
-- Name: logout_transactions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.logout_transactions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: logout_transactions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.logout_transactions_id_seq OWNED BY public.logout_transactions.id;


--
-- Name: op_app_authority_stop_causes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_app_authority_stop_causes (
    id bigint CONSTRAINT op_authority_stop_causes_id_not_null NOT NULL
);
ALTER TABLE ONLY public.op_app_authority_stop_causes ALTER COLUMN id SET (pg_attver=59114672);


--
-- Name: op_app_authority_stop_causes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.op_app_authority_stop_causes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: op_app_authority_stop_causes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.op_app_authority_stop_causes_id_seq OWNED BY public.op_app_authority_stop_causes.id;


--
-- Name: op_app_authority_stop_epoch_cutoffs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_app_authority_stop_epoch_cutoffs (
    id bigint CONSTRAINT op_authority_stop_epoch_cutoffs_id_not_null NOT NULL,
    stop_id bigint CONSTRAINT op_authority_stop_epoch_cutoffs_stop_id_not_null NOT NULL,
    cutoff_epoch bigint CONSTRAINT op_authority_stop_epoch_cutoffs_cutoff_epoch_not_null NOT NULL,
    created_at timestamp(6) with time zone CONSTRAINT op_authority_stop_epoch_cutoffs_created_at_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT op_authority_stop_epoch_cutoffs_updated_at_not_null NOT NULL,
    CONSTRAINT chk_op_app_stop_cutoffs_epoch CHECK ((cutoff_epoch >= 1))
);
ALTER TABLE ONLY public.op_app_authority_stop_epoch_cutoffs ALTER COLUMN id SET (pg_attver=59124176);
ALTER TABLE ONLY public.op_app_authority_stop_epoch_cutoffs ALTER COLUMN stop_id SET (pg_attver=59124176);
ALTER TABLE ONLY public.op_app_authority_stop_epoch_cutoffs ALTER COLUMN cutoff_epoch SET (pg_attver=59124176);
ALTER TABLE ONLY public.op_app_authority_stop_epoch_cutoffs ALTER COLUMN created_at SET (pg_attver=59124176);
ALTER TABLE ONLY public.op_app_authority_stop_epoch_cutoffs ALTER COLUMN updated_at SET (pg_attver=59124176);


--
-- Name: op_app_authority_stop_epoch_cutoffs_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.op_app_authority_stop_epoch_cutoffs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: op_app_authority_stop_epoch_cutoffs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.op_app_authority_stop_epoch_cutoffs_id_seq OWNED BY public.op_app_authority_stop_epoch_cutoffs.id;


--
-- Name: op_app_authority_stop_grant_targets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_app_authority_stop_grant_targets (
    id bigint CONSTRAINT op_authority_stop_grant_targets_id_not_null NOT NULL,
    stop_id bigint CONSTRAINT op_authority_stop_grant_targets_stop_id_not_null NOT NULL,
    grant_id bigint CONSTRAINT op_authority_stop_grant_targets_grant_id_not_null NOT NULL,
    created_at timestamp(6) with time zone CONSTRAINT op_authority_stop_grant_targets_created_at_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT op_authority_stop_grant_targets_updated_at_not_null NOT NULL
);
ALTER TABLE ONLY public.op_app_authority_stop_grant_targets ALTER COLUMN id SET (pg_attver=59140104);
ALTER TABLE ONLY public.op_app_authority_stop_grant_targets ALTER COLUMN stop_id SET (pg_attver=59140104);
ALTER TABLE ONLY public.op_app_authority_stop_grant_targets ALTER COLUMN grant_id SET (pg_attver=59140104);
ALTER TABLE ONLY public.op_app_authority_stop_grant_targets ALTER COLUMN created_at SET (pg_attver=59140104);
ALTER TABLE ONLY public.op_app_authority_stop_grant_targets ALTER COLUMN updated_at SET (pg_attver=59140104);


--
-- Name: op_app_authority_stop_grant_targets_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.op_app_authority_stop_grant_targets_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: op_app_authority_stop_grant_targets_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.op_app_authority_stop_grant_targets_id_seq OWNED BY public.op_app_authority_stop_grant_targets.id;


--
-- Name: op_app_authority_stop_participant_statuses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_app_authority_stop_participant_statuses (
    id bigint CONSTRAINT op_authority_stop_participant_statuses_id_not_null NOT NULL
);
ALTER TABLE ONLY public.op_app_authority_stop_participant_statuses ALTER COLUMN id SET (pg_attver=59155240);


--
-- Name: op_app_authority_stop_participant_statuses_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.op_app_authority_stop_participant_statuses_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: op_app_authority_stop_participant_statuses_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.op_app_authority_stop_participant_statuses_id_seq OWNED BY public.op_app_authority_stop_participant_statuses.id;


--
-- Name: op_app_authority_stop_participants; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_app_authority_stop_participants (
    id bigint CONSTRAINT op_authority_stop_participants_id_not_null NOT NULL,
    stop_id bigint CONSTRAINT op_authority_stop_participants_stop_id_not_null NOT NULL,
    grant_id bigint CONSTRAINT op_authority_stop_participants_grant_id_not_null NOT NULL,
    status_id bigint CONSTRAINT op_authority_stop_participants_status_id_not_null NOT NULL,
    issuer character varying(255) CONSTRAINT op_authority_stop_participants_issuer_not_null NOT NULL,
    client_id character varying(64) CONSTRAINT op_authority_stop_participants_client_id_not_null NOT NULL,
    sid character varying(255) CONSTRAINT op_authority_stop_participants_sid_not_null NOT NULL,
    endpoint_identity character varying(255) CONSTRAINT op_authority_stop_participants_endpoint_identity_not_null NOT NULL,
    delivery_attempts integer DEFAULT 0 CONSTRAINT op_authority_stop_participants_delivery_attempts_not_null NOT NULL,
    next_attempt_at timestamp(6) with time zone CONSTRAINT op_authority_stop_participants_next_attempt_at_not_null NOT NULL,
    deadline_at timestamp(6) with time zone CONSTRAINT op_authority_stop_participants_deadline_at_not_null NOT NULL,
    lease_expires_at timestamp(6) with time zone CONSTRAINT op_authority_stop_participants_lease_expires_at_not_null NOT NULL,
    last_outcome character varying(64) CONSTRAINT op_authority_stop_participants_last_outcome_not_null NOT NULL,
    created_at timestamp(6) with time zone CONSTRAINT op_authority_stop_participants_created_at_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT op_authority_stop_participants_updated_at_not_null NOT NULL,
    CONSTRAINT chk_op_app_stop_participants_shape CHECK (((delivery_attempts >= 0) AND (deadline_at >= created_at)))
);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN id SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN stop_id SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN grant_id SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN status_id SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN issuer SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN client_id SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN sid SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN endpoint_identity SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN delivery_attempts SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN next_attempt_at SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN deadline_at SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN lease_expires_at SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN last_outcome SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN created_at SET (pg_attver=59164720);
ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN updated_at SET (pg_attver=59164720);


--
-- Name: op_app_authority_stop_participants_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.op_app_authority_stop_participants_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: op_app_authority_stop_participants_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.op_app_authority_stop_participants_id_seq OWNED BY public.op_app_authority_stop_participants.id;


--
-- Name: op_app_authority_stop_root_targets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_app_authority_stop_root_targets (
    id bigint CONSTRAINT op_authority_stop_root_targets_id_not_null NOT NULL,
    stop_id bigint CONSTRAINT op_authority_stop_root_targets_stop_id_not_null NOT NULL,
    root_id bigint CONSTRAINT op_authority_stop_root_targets_root_id_not_null NOT NULL,
    created_at timestamp(6) with time zone CONSTRAINT op_authority_stop_root_targets_created_at_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT op_authority_stop_root_targets_updated_at_not_null NOT NULL
);
ALTER TABLE ONLY public.op_app_authority_stop_root_targets ALTER COLUMN id SET (pg_attver=59201256);
ALTER TABLE ONLY public.op_app_authority_stop_root_targets ALTER COLUMN stop_id SET (pg_attver=59201256);
ALTER TABLE ONLY public.op_app_authority_stop_root_targets ALTER COLUMN root_id SET (pg_attver=59201256);
ALTER TABLE ONLY public.op_app_authority_stop_root_targets ALTER COLUMN created_at SET (pg_attver=59201256);
ALTER TABLE ONLY public.op_app_authority_stop_root_targets ALTER COLUMN updated_at SET (pg_attver=59201256);


--
-- Name: op_app_authority_stop_root_targets_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.op_app_authority_stop_root_targets_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: op_app_authority_stop_root_targets_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.op_app_authority_stop_root_targets_id_seq OWNED BY public.op_app_authority_stop_root_targets.id;


--
-- Name: op_app_authority_stop_scopes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_app_authority_stop_scopes (
    id bigint CONSTRAINT op_authority_stop_scopes_id_not_null NOT NULL
);
ALTER TABLE ONLY public.op_app_authority_stop_scopes ALTER COLUMN id SET (pg_attver=59219336);


--
-- Name: op_app_authority_stop_scopes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.op_app_authority_stop_scopes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: op_app_authority_stop_scopes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.op_app_authority_stop_scopes_id_seq OWNED BY public.op_app_authority_stop_scopes.id;


--
-- Name: op_app_authority_stops; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_app_authority_stops (
    id bigint CONSTRAINT op_authority_stops_id_not_null NOT NULL,
    public_id character varying(21) CONSTRAINT op_authority_stops_public_id_not_null NOT NULL,
    realm character varying(3) CONSTRAINT op_authority_stops_realm_not_null NOT NULL,
    cause_id bigint CONSTRAINT op_authority_stops_cause_id_not_null NOT NULL,
    scope_id bigint CONSTRAINT op_authority_stops_scope_id_not_null NOT NULL,
    principal_public_id character varying(255) CONSTRAINT op_authority_stops_principal_public_id_not_null NOT NULL,
    authority_evidence_ref character varying(128) CONSTRAINT op_authority_stops_authority_evidence_ref_not_null NOT NULL,
    idempotency_digest bytea CONSTRAINT op_authority_stops_idempotency_digest_not_null NOT NULL,
    occurred_at timestamp(6) with time zone CONSTRAINT op_authority_stops_occurred_at_not_null NOT NULL,
    created_at timestamp(6) with time zone CONSTRAINT op_authority_stops_created_at_not_null NOT NULL,
    updated_at timestamp(6) with time zone CONSTRAINT op_authority_stops_updated_at_not_null NOT NULL,
    CONSTRAINT chk_op_app_authority_stops_realm CHECK (((realm)::text = 'app'::text))
);
ALTER TABLE ONLY public.op_app_authority_stops ALTER COLUMN id SET (pg_attver=59232488);
ALTER TABLE ONLY public.op_app_authority_stops ALTER COLUMN public_id SET (pg_attver=59232488);
ALTER TABLE ONLY public.op_app_authority_stops ALTER COLUMN realm SET (pg_attver=59232488);
ALTER TABLE ONLY public.op_app_authority_stops ALTER COLUMN cause_id SET (pg_attver=59232488);
ALTER TABLE ONLY public.op_app_authority_stops ALTER COLUMN scope_id SET (pg_attver=59232488);
ALTER TABLE ONLY public.op_app_authority_stops ALTER COLUMN principal_public_id SET (pg_attver=59232488);
ALTER TABLE ONLY public.op_app_authority_stops ALTER COLUMN authority_evidence_ref SET (pg_attver=59232488);
ALTER TABLE ONLY public.op_app_authority_stops ALTER COLUMN idempotency_digest SET (pg_attver=59232488);
ALTER TABLE ONLY public.op_app_authority_stops ALTER COLUMN occurred_at SET (pg_attver=59232488);
ALTER TABLE ONLY public.op_app_authority_stops ALTER COLUMN created_at SET (pg_attver=59232488);
ALTER TABLE ONLY public.op_app_authority_stops ALTER COLUMN updated_at SET (pg_attver=59232488);


--
-- Name: op_app_authority_stops_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.op_app_authority_stops_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: op_app_authority_stops_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.op_app_authority_stops_id_seq OWNED BY public.op_app_authority_stops.id;


--
-- Name: op_app_governance_revocation_receipts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_app_governance_revocation_receipts (
    command_id uuid NOT NULL,
    issuer character varying(255) NOT NULL,
    command_digest bytea NOT NULL,
    command jsonb NOT NULL,
    committed_at timestamp with time zone NOT NULL,
    CONSTRAINT op_app_governance_receipt_command_shape CHECK (((jsonb_typeof(command) = 'object'::text) AND (command ?& ARRAY['realm'::text, 'sub'::text, 'scope'::text, 'actor'::text, 'reason'::text]) AND ((command - ARRAY['realm'::text, 'sub'::text, 'scope'::text, 'actor'::text, 'reason'::text, 'session_public_id'::text]) = '{}'::jsonb) AND ((command ->> 'realm'::text) = 'app'::text) AND (jsonb_typeof((command -> 'realm'::text)) = 'string'::text) AND (jsonb_typeof((command -> 'sub'::text)) = 'string'::text) AND ((command ->> 'sub'::text) ~ '\Acli_[A-Za-z0-9_-]{1,255}\Z'::text) AND (jsonb_typeof((command -> 'actor'::text)) = 'string'::text) AND ((command ->> 'actor'::text) ~ '\A(cli|opr)_[A-Za-z0-9_-]{1,255}\Z'::text) AND (jsonb_typeof((command -> 'reason'::text)) = 'string'::text) AND ((command ->> 'reason'::text) ~ '\A[a-z][a-z0-9_.-]{0,63}\Z'::text) AND (jsonb_typeof((command -> 'scope'::text)) = 'string'::text) AND ((((command ->> 'scope'::text) = 'all_sessions'::text) AND (NOT (command ? 'session_public_id'::text))) OR (((command ->> 'scope'::text) = 'session'::text) AND (command ? 'session_public_id'::text) AND (jsonb_typeof((command -> 'session_public_id'::text)) = 'string'::text) AND ((command ->> 'session_public_id'::text) ~ '\A[A-Za-z0-9_-]{21}\Z'::text))) AND (octet_length((command)::text) <= 4096))),
    CONSTRAINT op_app_governance_receipt_digest_length CHECK ((octet_length(command_digest) = 32)),
    CONSTRAINT op_app_governance_receipt_issuer_present CHECK ((char_length((issuer)::text) > 0))
);
ALTER TABLE ONLY public.op_app_governance_revocation_receipts ALTER COLUMN command_id SET (pg_attver=59266064);
ALTER TABLE ONLY public.op_app_governance_revocation_receipts ALTER COLUMN issuer SET (pg_attver=59266064);
ALTER TABLE ONLY public.op_app_governance_revocation_receipts ALTER COLUMN command_digest SET (pg_attver=59266064);
ALTER TABLE ONLY public.op_app_governance_revocation_receipts ALTER COLUMN command SET (pg_attver=59266064);
ALTER TABLE ONLY public.op_app_governance_revocation_receipts ALTER COLUMN committed_at SET (pg_attver=59266064);


--
-- Name: op_app_grant_logout_hints; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_app_grant_logout_hints (
    id bigint NOT NULL,
    grant_id bigint NOT NULL,
    id_token text NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.op_app_grant_logout_hints ALTER COLUMN id SET (pg_attver=59292296);
ALTER TABLE ONLY public.op_app_grant_logout_hints ALTER COLUMN grant_id SET (pg_attver=59292296);
ALTER TABLE ONLY public.op_app_grant_logout_hints ALTER COLUMN id_token SET (pg_attver=59292296);
ALTER TABLE ONLY public.op_app_grant_logout_hints ALTER COLUMN created_at SET (pg_attver=59292296);
ALTER TABLE ONLY public.op_app_grant_logout_hints ALTER COLUMN updated_at SET (pg_attver=59292296);


--
-- Name: op_app_grant_logout_hints_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.op_app_grant_logout_hints_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: op_app_grant_logout_hints_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.op_app_grant_logout_hints_id_seq OWNED BY public.op_app_grant_logout_hints.id;


--
-- Name: op_app_grants; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_app_grants (
    id bigint NOT NULL,
    client_token_id bigint NOT NULL,
    public_id character varying(21) NOT NULL,
    oidc_client_id character varying(64) NOT NULL,
    oidc_scope text,
    oidc_jti character varying,
    refresh_token_digest character varying,
    previous_refresh_token_digest character varying,
    refresh_token_expires_at timestamp(6) with time zone,
    refresh_token_rotated_at timestamp(6) with time zone,
    dpop_jkt character varying,
    last_used_at timestamp(6) with time zone,
    revoked_at timestamp(6) with time zone,
    last_logout_status character varying,
    last_logout_attempted_at timestamp(6) with time zone,
    logged_out_at timestamp(6) with time zone,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    oidc_auth_time timestamp(6) with time zone,
    oidc_acr character varying,
    oidc_amr text,
    oidc_nonce character varying,
    oidc_access_token_max_expires_at timestamp(6) with time zone,
    device_session_id bigint NOT NULL,
    refresh_generation bigint DEFAULT 0 NOT NULL,
    authentication_epoch bigint NOT NULL,
    subject_public_id character varying(255) NOT NULL,
    CONSTRAINT chk_op_app_grants_authentication_epoch CHECK ((authentication_epoch >= 0)),
    CONSTRAINT chk_op_app_grants_pid CHECK ((char_length((public_id)::text) = 21))
);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN id SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN client_token_id SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN public_id SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN oidc_client_id SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN oidc_scope SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN oidc_jti SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN refresh_token_digest SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN previous_refresh_token_digest SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN refresh_token_expires_at SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN refresh_token_rotated_at SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN dpop_jkt SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN last_used_at SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN revoked_at SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN last_logout_status SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN last_logout_attempted_at SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN logged_out_at SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN created_at SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN updated_at SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN oidc_auth_time SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN oidc_acr SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN oidc_amr SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN oidc_nonce SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN oidc_access_token_max_expires_at SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN device_session_id SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN refresh_generation SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN authentication_epoch SET (pg_attver=59313760);
ALTER TABLE ONLY public.op_app_grants ALTER COLUMN subject_public_id SET (pg_attver=59313760);


--
-- Name: op_app_grants_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.op_app_grants_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: op_app_grants_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.op_app_grants_id_seq OWNED BY public.op_app_grants.id;


--
-- Name: op_app_step_up_refresh_credentials; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_app_step_up_refresh_credentials (
    id bigint NOT NULL,
    grant_id bigint NOT NULL,
    verifier_digest character varying(96) NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.op_app_step_up_refresh_credentials ALTER COLUMN id SET (pg_attver=15722067144);
ALTER TABLE ONLY public.op_app_step_up_refresh_credentials ALTER COLUMN grant_id SET (pg_attver=15722067144);
ALTER TABLE ONLY public.op_app_step_up_refresh_credentials ALTER COLUMN verifier_digest SET (pg_attver=15722067144);
ALTER TABLE ONLY public.op_app_step_up_refresh_credentials ALTER COLUMN expires_at SET (pg_attver=15722067144);


--
-- Name: op_app_step_up_refresh_credentials_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.op_app_step_up_refresh_credentials_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: op_app_step_up_refresh_credentials_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.op_app_step_up_refresh_credentials_id_seq OWNED BY public.op_app_step_up_refresh_credentials.id;


--
-- Name: op_consumed_jtis; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_consumed_jtis (
    id bigint NOT NULL,
    purpose character varying(64) NOT NULL,
    issuer character varying(255) NOT NULL,
    realm character varying(3) NOT NULL,
    client_id character varying(64) NOT NULL,
    jti_digest character varying(64) NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    consumed_at timestamp(6) with time zone NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT chk_op_app_consumed_jtis_realm CHECK (((realm)::text = 'app'::text))
);
ALTER TABLE ONLY public.op_consumed_jtis ALTER COLUMN id SET (pg_attver=59350248);
ALTER TABLE ONLY public.op_consumed_jtis ALTER COLUMN purpose SET (pg_attver=59350248);
ALTER TABLE ONLY public.op_consumed_jtis ALTER COLUMN issuer SET (pg_attver=59350248);
ALTER TABLE ONLY public.op_consumed_jtis ALTER COLUMN realm SET (pg_attver=59350248);
ALTER TABLE ONLY public.op_consumed_jtis ALTER COLUMN client_id SET (pg_attver=59350248);
ALTER TABLE ONLY public.op_consumed_jtis ALTER COLUMN jti_digest SET (pg_attver=59350248);
ALTER TABLE ONLY public.op_consumed_jtis ALTER COLUMN expires_at SET (pg_attver=59350248);
ALTER TABLE ONLY public.op_consumed_jtis ALTER COLUMN consumed_at SET (pg_attver=59350248);
ALTER TABLE ONLY public.op_consumed_jtis ALTER COLUMN created_at SET (pg_attver=59350248);
ALTER TABLE ONLY public.op_consumed_jtis ALTER COLUMN updated_at SET (pg_attver=59350248);


--
-- Name: op_consumed_jtis_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.op_consumed_jtis_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: op_consumed_jtis_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.op_consumed_jtis_id_seq OWNED BY public.op_consumed_jtis.id;


--
-- Name: op_inbound_event_receipts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.op_inbound_event_receipts (
    id bigint NOT NULL,
    event_id uuid NOT NULL,
    issuer character varying(255) NOT NULL,
    realm character varying(3) NOT NULL,
    client_id character varying(64) NOT NULL,
    event_type character varying(64) NOT NULL,
    committed_at timestamp(6) with time zone NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT chk_op_app_inbound_event_receipts_realm CHECK (((realm)::text = 'app'::text))
);
ALTER TABLE ONLY public.op_inbound_event_receipts ALTER COLUMN id SET (pg_attver=59372800);
ALTER TABLE ONLY public.op_inbound_event_receipts ALTER COLUMN event_id SET (pg_attver=59372800);
ALTER TABLE ONLY public.op_inbound_event_receipts ALTER COLUMN issuer SET (pg_attver=59372800);
ALTER TABLE ONLY public.op_inbound_event_receipts ALTER COLUMN realm SET (pg_attver=59372800);
ALTER TABLE ONLY public.op_inbound_event_receipts ALTER COLUMN client_id SET (pg_attver=59372800);
ALTER TABLE ONLY public.op_inbound_event_receipts ALTER COLUMN event_type SET (pg_attver=59372800);
ALTER TABLE ONLY public.op_inbound_event_receipts ALTER COLUMN committed_at SET (pg_attver=59372800);
ALTER TABLE ONLY public.op_inbound_event_receipts ALTER COLUMN created_at SET (pg_attver=59372800);
ALTER TABLE ONLY public.op_inbound_event_receipts ALTER COLUMN updated_at SET (pg_attver=59372800);


--
-- Name: op_inbound_event_receipts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.op_inbound_event_receipts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: op_inbound_event_receipts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.op_inbound_event_receipts_id_seq OWNED BY public.op_inbound_event_receipts.id;


--
-- Name: schema_migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.schema_migrations (
    version character varying NOT NULL
);
ALTER TABLE ONLY public.schema_migrations ALTER COLUMN version SET (pg_attver=59393528);


--
-- Name: security_consumed_jtis; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.security_consumed_jtis (
    id bigint NOT NULL,
    purpose character varying NOT NULL,
    issuer character varying NOT NULL,
    jti_digest character varying NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.security_consumed_jtis ALTER COLUMN id SET (pg_attver=59405032);
ALTER TABLE ONLY public.security_consumed_jtis ALTER COLUMN purpose SET (pg_attver=59405032);
ALTER TABLE ONLY public.security_consumed_jtis ALTER COLUMN issuer SET (pg_attver=59405032);
ALTER TABLE ONLY public.security_consumed_jtis ALTER COLUMN jti_digest SET (pg_attver=59405032);
ALTER TABLE ONLY public.security_consumed_jtis ALTER COLUMN expires_at SET (pg_attver=59405032);
ALTER TABLE ONLY public.security_consumed_jtis ALTER COLUMN created_at SET (pg_attver=59405032);
ALTER TABLE ONLY public.security_consumed_jtis ALTER COLUMN updated_at SET (pg_attver=59405032);


--
-- Name: security_consumed_jtis_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.security_consumed_jtis_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: security_consumed_jtis_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.security_consumed_jtis_id_seq OWNED BY public.security_consumed_jtis.id;


--
-- Name: security_one_time_reveals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.security_one_time_reveals (
    id bigint NOT NULL,
    jti_digest character varying NOT NULL,
    actor_type character varying NOT NULL,
    actor_id bigint NOT NULL,
    session_nonce_digest character varying NOT NULL,
    purpose character varying NOT NULL,
    encrypted_payload text NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    consumed_at timestamp(6) with time zone,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.security_one_time_reveals ALTER COLUMN id SET (pg_attver=59427968);
ALTER TABLE ONLY public.security_one_time_reveals ALTER COLUMN jti_digest SET (pg_attver=59427968);
ALTER TABLE ONLY public.security_one_time_reveals ALTER COLUMN actor_type SET (pg_attver=59427968);
ALTER TABLE ONLY public.security_one_time_reveals ALTER COLUMN actor_id SET (pg_attver=59427968);
ALTER TABLE ONLY public.security_one_time_reveals ALTER COLUMN session_nonce_digest SET (pg_attver=59427968);
ALTER TABLE ONLY public.security_one_time_reveals ALTER COLUMN purpose SET (pg_attver=59427968);
ALTER TABLE ONLY public.security_one_time_reveals ALTER COLUMN encrypted_payload SET (pg_attver=59427968);
ALTER TABLE ONLY public.security_one_time_reveals ALTER COLUMN expires_at SET (pg_attver=59427968);
ALTER TABLE ONLY public.security_one_time_reveals ALTER COLUMN consumed_at SET (pg_attver=59427968);
ALTER TABLE ONLY public.security_one_time_reveals ALTER COLUMN created_at SET (pg_attver=59427968);
ALTER TABLE ONLY public.security_one_time_reveals ALTER COLUMN updated_at SET (pg_attver=59427968);


--
-- Name: security_one_time_reveals_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.security_one_time_reveals_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: security_one_time_reveals_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.security_one_time_reveals_id_seq OWNED BY public.security_one_time_reveals.id;


--
-- Name: turnstile_replays; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.turnstile_replays (
    id bigint NOT NULL,
    ceremony_id character varying NOT NULL,
    token_digest character varying NOT NULL,
    action character varying,
    hostname character varying,
    cdata character varying,
    expires_at timestamp(6) with time zone NOT NULL,
    consumed_at timestamp(6) with time zone,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.turnstile_replays ALTER COLUMN id SET (pg_attver=59455584);
ALTER TABLE ONLY public.turnstile_replays ALTER COLUMN ceremony_id SET (pg_attver=59455584);
ALTER TABLE ONLY public.turnstile_replays ALTER COLUMN token_digest SET (pg_attver=59455584);
ALTER TABLE ONLY public.turnstile_replays ALTER COLUMN action SET (pg_attver=59455584);
ALTER TABLE ONLY public.turnstile_replays ALTER COLUMN hostname SET (pg_attver=59455584);
ALTER TABLE ONLY public.turnstile_replays ALTER COLUMN cdata SET (pg_attver=59455584);
ALTER TABLE ONLY public.turnstile_replays ALTER COLUMN expires_at SET (pg_attver=59455584);
ALTER TABLE ONLY public.turnstile_replays ALTER COLUMN consumed_at SET (pg_attver=59455584);
ALTER TABLE ONLY public.turnstile_replays ALTER COLUMN created_at SET (pg_attver=59455584);
ALTER TABLE ONLY public.turnstile_replays ALTER COLUMN updated_at SET (pg_attver=59455584);


--
-- Name: turnstile_replays_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.turnstile_replays_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: turnstile_replays_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.turnstile_replays_id_seq OWNED BY public.turnstile_replays.id;


--
-- Name: user_verifications_user_token_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.user_verifications_user_token_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: user_verifications_user_token_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.user_verifications_user_token_id_seq OWNED BY public.client_verifications.user_token_id;


--
-- Name: base_sign_in_activation_credentials id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_activation_credentials ALTER COLUMN id SET DEFAULT nextval('public.base_sign_in_activation_credentials_id_seq'::regclass);


--
-- Name: base_sign_in_activations id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_activations ALTER COLUMN id SET DEFAULT nextval('public.base_sign_in_activations_id_seq'::regclass);


--
-- Name: base_sign_in_cookie_deliveries id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_cookie_deliveries ALTER COLUMN id SET DEFAULT nextval('public.base_sign_in_cookie_deliveries_id_seq'::regclass);


--
-- Name: base_sign_in_cookie_delivery_consumptions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_cookie_delivery_consumptions ALTER COLUMN id SET DEFAULT nextval('public.base_sign_in_cookie_delivery_consumptions_id_seq'::regclass);


--
-- Name: base_sign_in_prior_revocations id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_prior_revocations ALTER COLUMN id SET DEFAULT nextval('public.base_sign_in_prior_revocations_id_seq'::regclass);


--
-- Name: base_sign_in_reservations id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_reservations ALTER COLUMN id SET DEFAULT nextval('public.base_sign_in_reservations_id_seq'::regclass);


--
-- Name: client_auth_admission_binding_statuses id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_admission_binding_statuses ALTER COLUMN id SET DEFAULT nextval('public.client_auth_admission_binding_statuses_id_seq'::regclass);


--
-- Name: client_auth_admission_bindings id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_admission_bindings ALTER COLUMN id SET DEFAULT nextval('public.client_auth_admission_bindings_id_seq'::regclass);


--
-- Name: client_auth_ceremony_session_statuses id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_ceremony_session_statuses ALTER COLUMN id SET DEFAULT nextval('public.client_auth_ceremony_session_statuses_id_seq'::regclass);


--
-- Name: client_auth_ceremony_sessions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_ceremony_sessions ALTER COLUMN id SET DEFAULT nextval('public.client_auth_ceremony_sessions_id_seq'::regclass);


--
-- Name: client_device_sessions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_device_sessions ALTER COLUMN id SET DEFAULT nextval('public.client_device_sessions_id_seq'::regclass);


--
-- Name: client_dpop_proof_states id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_dpop_proof_states ALTER COLUMN id SET DEFAULT nextval('public.client_dpop_proof_states_id_seq'::regclass);


--
-- Name: client_email_ceremony_transactions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_email_ceremony_transactions ALTER COLUMN id SET DEFAULT nextval('public.client_email_ceremony_transactions_id_seq'::regclass);


--
-- Name: client_emergency_sign_in_operations id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_emergency_sign_in_operations ALTER COLUMN id SET DEFAULT nextval('public.client_emergency_sign_in_operations_id_seq'::regclass);


--
-- Name: client_first_totp_enrollments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_first_totp_enrollments ALTER COLUMN id SET DEFAULT nextval('public.client_first_totp_enrollments_id_seq'::regclass);


--
-- Name: client_oauth_callback_states id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oauth_callback_states ALTER COLUMN id SET DEFAULT nextval('public.client_oauth_callback_states_id_seq'::regclass);


--
-- Name: client_oidc_authorization_codes transaction_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_authorization_codes ALTER COLUMN transaction_id SET DEFAULT nextval('public.client_oidc_authorization_codes_transaction_id_seq'::regclass);


--
-- Name: client_oidc_authorization_pkce_challenges id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_authorization_pkce_challenges ALTER COLUMN id SET DEFAULT nextval('public.client_oidc_authorization_pkce_challenges_id_seq'::regclass);


--
-- Name: client_oidc_authorization_transaction_statuses id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_authorization_transaction_statuses ALTER COLUMN id SET DEFAULT nextval('public.client_oidc_authorization_transaction_statuses_id_seq'::regclass);


--
-- Name: client_oidc_authorization_transactions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_authorization_transactions ALTER COLUMN id SET DEFAULT nextval('public.client_oidc_authorization_transactions_id_seq'::regclass);


--
-- Name: client_oidc_connections id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_connections ALTER COLUMN id SET DEFAULT nextval('public.client_oidc_connections_id_seq'::regclass);


--
-- Name: client_oidc_par_contexts transaction_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_par_contexts ALTER COLUMN transaction_id SET DEFAULT nextval('public.client_oidc_par_contexts_transaction_id_seq'::regclass);


--
-- Name: client_oidc_session_resolutions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_session_resolutions ALTER COLUMN id SET DEFAULT nextval('public.client_oidc_session_resolutions_id_seq'::regclass);


--
-- Name: client_oidc_step_up_bindings authorization_transaction_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_step_up_bindings ALTER COLUMN authorization_transaction_id SET DEFAULT nextval('public.client_oidc_step_up_bindings_authorization_transaction_id_seq'::regclass);


--
-- Name: client_passkey_ceremony_transactions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_passkey_ceremony_transactions ALTER COLUMN id SET DEFAULT nextval('public.client_passkey_ceremony_transactions_id_seq'::regclass);


--
-- Name: client_secret_credential_ceremony_transactions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions ALTER COLUMN id SET DEFAULT nextval('public.client_secret_credential_ceremony_transactions_id_seq'::regclass);


--
-- Name: client_secret_sign_in_receipts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_secret_sign_in_receipts ALTER COLUMN id SET DEFAULT nextval('public.client_secret_sign_in_receipts_id_seq'::regclass);


--
-- Name: client_sensitive_admission_attachments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_attachments ALTER COLUMN id SET DEFAULT nextval('public.client_sensitive_admission_attachments_id_seq'::regclass);


--
-- Name: client_sensitive_admission_audit_attempts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_audit_attempts ALTER COLUMN id SET DEFAULT nextval('public.client_sensitive_admission_audit_attempts_id_seq'::regclass);


--
-- Name: client_sensitive_admission_audit_outboxes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes ALTER COLUMN id SET DEFAULT nextval('public.client_sensitive_admission_audit_outboxes_id_seq'::regclass);


--
-- Name: client_sensitive_admission_confirmations id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_confirmations ALTER COLUMN id SET DEFAULT nextval('public.client_sensitive_admission_confirmations_id_seq'::regclass);


--
-- Name: client_sensitive_admission_redemptions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_redemptions ALTER COLUMN id SET DEFAULT nextval('public.client_sensitive_admission_redemptions_id_seq'::regclass);


--
-- Name: client_sensitive_admission_sessions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_sessions ALTER COLUMN id SET DEFAULT nextval('public.client_sensitive_admission_sessions_id_seq'::regclass);


--
-- Name: client_sensitive_admissions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admissions ALTER COLUMN id SET DEFAULT nextval('public.client_sensitive_admissions_id_seq'::regclass);


--
-- Name: client_session_limit_resolution_states id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_session_limit_resolution_states ALTER COLUMN id SET DEFAULT nextval('public.client_session_limit_resolution_states_id_seq'::regclass);


--
-- Name: client_session_limit_resolution_transactions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_session_limit_resolution_transactions ALTER COLUMN id SET DEFAULT nextval('public.client_session_limit_resolution_transactions_id_seq'::regclass);


--
-- Name: client_sign_in_flow_states id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_in_flow_states ALTER COLUMN id SET DEFAULT nextval('public.client_sign_in_flow_states_id_seq'::regclass);


--
-- Name: client_sign_in_flows id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_in_flows ALTER COLUMN id SET DEFAULT nextval('public.client_sign_in_flows_id_seq'::regclass);


--
-- Name: client_sign_up_flow_cleanup_statuses id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_up_flow_cleanup_statuses ALTER COLUMN id SET DEFAULT nextval('public.client_sign_up_flow_cleanup_statuses_id_seq'::regclass);


--
-- Name: client_sign_up_flow_statuses id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_up_flow_statuses ALTER COLUMN id SET DEFAULT nextval('public.client_sign_up_flow_statuses_id_seq'::regclass);


--
-- Name: client_sign_up_flows id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_up_flows ALTER COLUMN id SET DEFAULT nextval('public.client_sign_up_flows_id_seq'::regclass);


--
-- Name: client_social_ceremony_transactions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_social_ceremony_transactions ALTER COLUMN id SET DEFAULT nextval('public.client_social_ceremony_transactions_id_seq'::regclass);


--
-- Name: client_step_up_audit_outbox_attempts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_audit_outbox_attempts ALTER COLUMN id SET DEFAULT nextval('public.client_step_up_audit_outbox_attempts_id_seq'::regclass);


--
-- Name: client_step_up_audit_outbox_delivery_states id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_audit_outbox_delivery_states ALTER COLUMN id SET DEFAULT nextval('public.client_step_up_audit_outbox_delivery_states_id_seq'::regclass);


--
-- Name: client_step_up_audit_outboxes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN id SET DEFAULT nextval('public.client_step_up_audit_outboxes_id_seq'::regclass);
ALTER TABLE ONLY public.client_step_up_audit_outboxes ALTER COLUMN session_id_digest SET (pg_attver=10866519552);


--
-- Name: client_step_up_ceremony_transactions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_ceremony_transactions ALTER COLUMN id SET DEFAULT nextval('public.client_step_up_ceremony_transactions_id_seq'::regclass);


--
-- Name: client_step_up_commits id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_commits ALTER COLUMN id SET DEFAULT nextval('public.client_step_up_commits_id_seq'::regclass);


--
-- Name: client_step_up_context_states id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_context_states ALTER COLUMN id SET DEFAULT nextval('public.client_step_up_context_states_id_seq'::regclass);


--
-- Name: client_step_up_context_transitions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_context_transitions ALTER COLUMN id SET DEFAULT nextval('public.client_step_up_context_transitions_id_seq'::regclass);


--
-- Name: client_step_up_contexts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_contexts ALTER COLUMN id SET DEFAULT nextval('public.client_step_up_contexts_id_seq'::regclass);


--
-- Name: client_step_up_evidence_states id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_evidence_states ALTER COLUMN id SET DEFAULT nextval('public.client_step_up_evidence_states_id_seq'::regclass);


--
-- Name: client_step_up_sessions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_sessions ALTER COLUMN id SET DEFAULT nextval('public.client_step_up_sessions_id_seq'::regclass);


--
-- Name: client_telephone_ceremony_transactions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_telephone_ceremony_transactions ALTER COLUMN id SET DEFAULT nextval('public.client_telephone_ceremony_transactions_id_seq'::regclass);


--
-- Name: client_token_binding_methods id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_token_binding_methods ALTER COLUMN id SET DEFAULT nextval('public.client_token_binding_methods_id_seq'::regclass);


--
-- Name: client_token_dbsc_statuses id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_token_dbsc_statuses ALTER COLUMN id SET DEFAULT nextval('public.client_token_dbsc_statuses_id_seq'::regclass);


--
-- Name: client_token_kinds id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_token_kinds ALTER COLUMN id SET DEFAULT nextval('public.client_token_kinds_id_seq'::regclass);


--
-- Name: client_token_statuses id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_token_statuses ALTER COLUMN id SET DEFAULT nextval('public.client_token_statuses_id_seq'::regclass);


--
-- Name: client_tokens id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_tokens ALTER COLUMN id SET DEFAULT nextval('public.client_tokens_id_seq'::regclass);


--
-- Name: client_totp_ceremony_transactions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_totp_ceremony_transactions ALTER COLUMN id SET DEFAULT nextval('public.client_totp_ceremony_transactions_id_seq'::regclass);


--
-- Name: client_verifications id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_verifications ALTER COLUMN id SET DEFAULT nextval('public.client_verifications_id_seq'::regclass);


--
-- Name: client_visa_sensitive_admissions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_visa_sensitive_admissions ALTER COLUMN id SET DEFAULT nextval('public.client_visa_sensitive_admissions_id_seq'::regclass);


--
-- Name: client_visa_social_link_admissions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_visa_social_link_admissions ALTER COLUMN id SET DEFAULT nextval('public.client_visa_social_link_admissions_id_seq'::regclass);


--
-- Name: identity_passkey_ceremony_candidates id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.identity_passkey_ceremony_candidates ALTER COLUMN id SET DEFAULT nextval('public.identity_passkey_ceremony_candidates_id_seq'::regclass);


--
-- Name: identity_secret_credential_ceremony_candidates id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates ALTER COLUMN id SET DEFAULT nextval('public.identity_secret_credential_ceremony_candidates_id_seq'::regclass);


--
-- Name: identity_social_ceremony_candidates id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.identity_social_ceremony_candidates ALTER COLUMN id SET DEFAULT nextval('public.identity_social_ceremony_candidates_id_seq'::regclass);


--
-- Name: identity_totp_ceremony_candidates id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.identity_totp_ceremony_candidates ALTER COLUMN id SET DEFAULT nextval('public.identity_totp_ceremony_candidates_id_seq'::regclass);


--
-- Name: logout_transactions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.logout_transactions ALTER COLUMN id SET DEFAULT nextval('public.logout_transactions_id_seq'::regclass);


--
-- Name: op_app_authority_stop_causes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_causes ALTER COLUMN id SET DEFAULT nextval('public.op_app_authority_stop_causes_id_seq'::regclass);


--
-- Name: op_app_authority_stop_epoch_cutoffs id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_epoch_cutoffs ALTER COLUMN id SET DEFAULT nextval('public.op_app_authority_stop_epoch_cutoffs_id_seq'::regclass);


--
-- Name: op_app_authority_stop_grant_targets id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_grant_targets ALTER COLUMN id SET DEFAULT nextval('public.op_app_authority_stop_grant_targets_id_seq'::regclass);


--
-- Name: op_app_authority_stop_participant_statuses id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_participant_statuses ALTER COLUMN id SET DEFAULT nextval('public.op_app_authority_stop_participant_statuses_id_seq'::regclass);


--
-- Name: op_app_authority_stop_participants id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_participants ALTER COLUMN id SET DEFAULT nextval('public.op_app_authority_stop_participants_id_seq'::regclass);


--
-- Name: op_app_authority_stop_root_targets id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_root_targets ALTER COLUMN id SET DEFAULT nextval('public.op_app_authority_stop_root_targets_id_seq'::regclass);


--
-- Name: op_app_authority_stop_scopes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_scopes ALTER COLUMN id SET DEFAULT nextval('public.op_app_authority_stop_scopes_id_seq'::regclass);


--
-- Name: op_app_authority_stops id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stops ALTER COLUMN id SET DEFAULT nextval('public.op_app_authority_stops_id_seq'::regclass);


--
-- Name: op_app_grant_logout_hints id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_grant_logout_hints ALTER COLUMN id SET DEFAULT nextval('public.op_app_grant_logout_hints_id_seq'::regclass);


--
-- Name: op_app_grants id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_grants ALTER COLUMN id SET DEFAULT nextval('public.op_app_grants_id_seq'::regclass);


--
-- Name: op_app_step_up_refresh_credentials id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_step_up_refresh_credentials ALTER COLUMN id SET DEFAULT nextval('public.op_app_step_up_refresh_credentials_id_seq'::regclass);


--
-- Name: op_consumed_jtis id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_consumed_jtis ALTER COLUMN id SET DEFAULT nextval('public.op_consumed_jtis_id_seq'::regclass);


--
-- Name: op_inbound_event_receipts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_inbound_event_receipts ALTER COLUMN id SET DEFAULT nextval('public.op_inbound_event_receipts_id_seq'::regclass);


--
-- Name: security_consumed_jtis id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.security_consumed_jtis ALTER COLUMN id SET DEFAULT nextval('public.security_consumed_jtis_id_seq'::regclass);


--
-- Name: security_one_time_reveals id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.security_one_time_reveals ALTER COLUMN id SET DEFAULT nextval('public.security_one_time_reveals_id_seq'::regclass);


--
-- Name: turnstile_replays id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.turnstile_replays ALTER COLUMN id SET DEFAULT nextval('public.turnstile_replays_id_seq'::regclass);


--
-- Name: ar_internal_metadata ar_internal_metadata_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ar_internal_metadata
    ADD CONSTRAINT ar_internal_metadata_pkey PRIMARY KEY (key);


--
-- Name: base_sign_in_activation_credentials base_sign_in_activation_credentials_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_activation_credentials
    ADD CONSTRAINT base_sign_in_activation_credentials_pkey PRIMARY KEY (id);


--
-- Name: base_sign_in_activations base_sign_in_activations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_activations
    ADD CONSTRAINT base_sign_in_activations_pkey PRIMARY KEY (id);


--
-- Name: base_sign_in_cookie_deliveries base_sign_in_cookie_deliveries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_cookie_deliveries
    ADD CONSTRAINT base_sign_in_cookie_deliveries_pkey PRIMARY KEY (id);


--
-- Name: base_sign_in_cookie_delivery_consumptions base_sign_in_cookie_delivery_consumptions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_cookie_delivery_consumptions
    ADD CONSTRAINT base_sign_in_cookie_delivery_consumptions_pkey PRIMARY KEY (id);


--
-- Name: base_sign_in_prior_revocations base_sign_in_prior_revocations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_prior_revocations
    ADD CONSTRAINT base_sign_in_prior_revocations_pkey PRIMARY KEY (id);


--
-- Name: base_sign_in_reservations base_sign_in_reservations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_reservations
    ADD CONSTRAINT base_sign_in_reservations_pkey PRIMARY KEY (id);


--
-- Name: client_auth_admission_binding_statuses client_auth_admission_binding_statuses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_admission_binding_statuses
    ADD CONSTRAINT client_auth_admission_binding_statuses_pkey PRIMARY KEY (id);


--
-- Name: client_auth_admission_bindings client_auth_admission_bindings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_admission_bindings
    ADD CONSTRAINT client_auth_admission_bindings_pkey PRIMARY KEY (id);


--
-- Name: client_auth_bootstrap_tickets client_auth_bootstrap_tickets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_bootstrap_tickets
    ADD CONSTRAINT client_auth_bootstrap_tickets_pkey PRIMARY KEY (parent_digest);


--
-- Name: client_auth_ceremony_session_statuses client_auth_ceremony_session_statuses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_ceremony_session_statuses
    ADD CONSTRAINT client_auth_ceremony_session_statuses_pkey PRIMARY KEY (id);


--
-- Name: client_auth_ceremony_sessions client_auth_ceremony_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_ceremony_sessions
    ADD CONSTRAINT client_auth_ceremony_sessions_pkey PRIMARY KEY (id);


--
-- Name: client_device_sessions client_device_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_device_sessions
    ADD CONSTRAINT client_device_sessions_pkey PRIMARY KEY (id);


--
-- Name: client_dpop_proof_states client_dpop_proof_states_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_dpop_proof_states
    ADD CONSTRAINT client_dpop_proof_states_pkey PRIMARY KEY (id);


--
-- Name: client_email_ceremony_transactions client_email_ceremony_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_email_ceremony_transactions
    ADD CONSTRAINT client_email_ceremony_transactions_pkey PRIMARY KEY (id);


--
-- Name: client_emergency_sign_in_operations client_emergency_sign_in_operations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_emergency_sign_in_operations
    ADD CONSTRAINT client_emergency_sign_in_operations_pkey PRIMARY KEY (id);


--
-- Name: client_first_totp_enrollments client_first_totp_enrollments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_first_totp_enrollments
    ADD CONSTRAINT client_first_totp_enrollments_pkey PRIMARY KEY (id);


--
-- Name: client_oauth_callback_states client_oauth_callback_states_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oauth_callback_states
    ADD CONSTRAINT client_oauth_callback_states_pkey PRIMARY KEY (id);


--
-- Name: client_oidc_authorization_codes client_oidc_authorization_codes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_authorization_codes
    ADD CONSTRAINT client_oidc_authorization_codes_pkey PRIMARY KEY (transaction_id);


--
-- Name: client_oidc_authorization_pkce_challenges client_oidc_authorization_pkce_challenges_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_authorization_pkce_challenges
    ADD CONSTRAINT client_oidc_authorization_pkce_challenges_pkey PRIMARY KEY (id);


--
-- Name: client_oidc_authorization_transaction_statuses client_oidc_authorization_transaction_statuses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_authorization_transaction_statuses
    ADD CONSTRAINT client_oidc_authorization_transaction_statuses_pkey PRIMARY KEY (id);


--
-- Name: client_oidc_authorization_transactions client_oidc_authorization_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_authorization_transactions
    ADD CONSTRAINT client_oidc_authorization_transactions_pkey PRIMARY KEY (id);


--
-- Name: client_oidc_connections client_oidc_connections_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_connections
    ADD CONSTRAINT client_oidc_connections_pkey PRIMARY KEY (id);


--
-- Name: client_oidc_par_contexts client_oidc_par_contexts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_par_contexts
    ADD CONSTRAINT client_oidc_par_contexts_pkey PRIMARY KEY (transaction_id);


--
-- Name: client_oidc_par_receipts client_oidc_par_receipts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_par_receipts
    ADD CONSTRAINT client_oidc_par_receipts_pkey PRIMARY KEY (reference_digest);


--
-- Name: client_oidc_pushed_requests client_oidc_pushed_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_pushed_requests
    ADD CONSTRAINT client_oidc_pushed_requests_pkey PRIMARY KEY (reference_digest);


--
-- Name: client_oidc_session_resolutions client_oidc_session_resolutions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_session_resolutions
    ADD CONSTRAINT client_oidc_session_resolutions_pkey PRIMARY KEY (id);


--
-- Name: client_oidc_sign_toggle_references client_oidc_sign_toggle_references_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_sign_toggle_references
    ADD CONSTRAINT client_oidc_sign_toggle_references_pkey PRIMARY KEY (reference_digest);


--
-- Name: client_oidc_step_up_bindings client_oidc_step_up_bindings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_step_up_bindings
    ADD CONSTRAINT client_oidc_step_up_bindings_pkey PRIMARY KEY (authorization_transaction_id);


--
-- Name: client_oidc_step_up_requests client_oidc_step_up_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_step_up_requests
    ADD CONSTRAINT client_oidc_step_up_requests_pkey PRIMARY KEY (reference_digest);


--
-- Name: client_passkey_ceremony_transactions client_passkey_ceremony_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_passkey_ceremony_transactions
    ADD CONSTRAINT client_passkey_ceremony_transactions_pkey PRIMARY KEY (id);


--
-- Name: client_secret_credential_ceremony_transactions client_secret_credential_ceremony_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_secret_credential_ceremony_transactions
    ADD CONSTRAINT client_secret_credential_ceremony_transactions_pkey PRIMARY KEY (id);


--
-- Name: client_secret_sign_in_receipts client_secret_sign_in_receipts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_secret_sign_in_receipts
    ADD CONSTRAINT client_secret_sign_in_receipts_pkey PRIMARY KEY (id);


--
-- Name: client_sensitive_admission_attachments client_sensitive_admission_attachments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_attachments
    ADD CONSTRAINT client_sensitive_admission_attachments_pkey PRIMARY KEY (id);


--
-- Name: client_sensitive_admission_audit_attempts client_sensitive_admission_audit_attempts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_audit_attempts
    ADD CONSTRAINT client_sensitive_admission_audit_attempts_pkey PRIMARY KEY (id);


--
-- Name: client_sensitive_admission_audit_outboxes client_sensitive_admission_audit_outboxes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes
    ADD CONSTRAINT client_sensitive_admission_audit_outboxes_pkey PRIMARY KEY (id);


--
-- Name: client_sensitive_admission_confirmations client_sensitive_admission_confirmations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_confirmations
    ADD CONSTRAINT client_sensitive_admission_confirmations_pkey PRIMARY KEY (id);


--
-- Name: client_sensitive_admission_redemptions client_sensitive_admission_redemptions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_redemptions
    ADD CONSTRAINT client_sensitive_admission_redemptions_pkey PRIMARY KEY (id);


--
-- Name: client_sensitive_admission_sessions client_sensitive_admission_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_sessions
    ADD CONSTRAINT client_sensitive_admission_sessions_pkey PRIMARY KEY (id);


--
-- Name: client_sensitive_admissions client_sensitive_admissions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admissions
    ADD CONSTRAINT client_sensitive_admissions_pkey PRIMARY KEY (id);


--
-- Name: client_session_limit_resolution_states client_session_limit_resolution_states_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_session_limit_resolution_states
    ADD CONSTRAINT client_session_limit_resolution_states_pkey PRIMARY KEY (id);


--
-- Name: client_session_limit_resolution_transactions client_session_limit_resolution_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_session_limit_resolution_transactions
    ADD CONSTRAINT client_session_limit_resolution_transactions_pkey PRIMARY KEY (id);


--
-- Name: client_sign_in_flow_states client_sign_in_flow_states_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_in_flow_states
    ADD CONSTRAINT client_sign_in_flow_states_pkey PRIMARY KEY (id);


--
-- Name: client_sign_in_flows client_sign_in_flows_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_in_flows
    ADD CONSTRAINT client_sign_in_flows_pkey PRIMARY KEY (id);


--
-- Name: client_sign_up_flow_cleanup_statuses client_sign_up_flow_cleanup_statuses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_up_flow_cleanup_statuses
    ADD CONSTRAINT client_sign_up_flow_cleanup_statuses_pkey PRIMARY KEY (id);


--
-- Name: client_sign_up_flow_statuses client_sign_up_flow_statuses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_up_flow_statuses
    ADD CONSTRAINT client_sign_up_flow_statuses_pkey PRIMARY KEY (id);


--
-- Name: client_sign_up_flows client_sign_up_flows_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_up_flows
    ADD CONSTRAINT client_sign_up_flows_pkey PRIMARY KEY (id);


--
-- Name: client_social_ceremony_transactions client_social_ceremony_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_social_ceremony_transactions
    ADD CONSTRAINT client_social_ceremony_transactions_pkey PRIMARY KEY (id);


--
-- Name: client_step_up_audit_outbox_attempts client_step_up_audit_outbox_attempts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_audit_outbox_attempts
    ADD CONSTRAINT client_step_up_audit_outbox_attempts_pkey PRIMARY KEY (id);


--
-- Name: client_step_up_audit_outbox_delivery_states client_step_up_audit_outbox_delivery_states_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_audit_outbox_delivery_states
    ADD CONSTRAINT client_step_up_audit_outbox_delivery_states_pkey PRIMARY KEY (id);


--
-- Name: client_step_up_audit_outboxes client_step_up_audit_outboxes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_audit_outboxes
    ADD CONSTRAINT client_step_up_audit_outboxes_pkey PRIMARY KEY (id);


--
-- Name: client_step_up_ceremony_transactions client_step_up_ceremony_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_ceremony_transactions
    ADD CONSTRAINT client_step_up_ceremony_transactions_pkey PRIMARY KEY (id);


--
-- Name: client_step_up_commits client_step_up_commits_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_commits
    ADD CONSTRAINT client_step_up_commits_pkey PRIMARY KEY (id);


--
-- Name: client_step_up_context_states client_step_up_context_states_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_context_states
    ADD CONSTRAINT client_step_up_context_states_pkey PRIMARY KEY (id);


--
-- Name: client_step_up_context_transitions client_step_up_context_transitions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_context_transitions
    ADD CONSTRAINT client_step_up_context_transitions_pkey PRIMARY KEY (id);


--
-- Name: client_step_up_contexts client_step_up_contexts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_contexts
    ADD CONSTRAINT client_step_up_contexts_pkey PRIMARY KEY (id);


--
-- Name: client_step_up_evidence_states client_step_up_evidence_states_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_evidence_states
    ADD CONSTRAINT client_step_up_evidence_states_pkey PRIMARY KEY (id);


--
-- Name: client_step_up_sessions client_step_up_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_sessions
    ADD CONSTRAINT client_step_up_sessions_pkey PRIMARY KEY (id);


--
-- Name: client_telephone_ceremony_transactions client_telephone_ceremony_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_telephone_ceremony_transactions
    ADD CONSTRAINT client_telephone_ceremony_transactions_pkey PRIMARY KEY (id);


--
-- Name: client_token_binding_methods client_token_binding_methods_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_token_binding_methods
    ADD CONSTRAINT client_token_binding_methods_pkey PRIMARY KEY (id);


--
-- Name: client_token_dbsc_challenges client_token_dbsc_challenges_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_token_dbsc_challenges
    ADD CONSTRAINT client_token_dbsc_challenges_pkey PRIMARY KEY (token_id, purpose);


--
-- Name: client_token_dbsc_credentials client_token_dbsc_credentials_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_token_dbsc_credentials
    ADD CONSTRAINT client_token_dbsc_credentials_pkey PRIMARY KEY (token_id);



--
-- Name: client_token_dbsc_statuses client_token_dbsc_statuses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_token_dbsc_statuses
    ADD CONSTRAINT client_token_dbsc_statuses_pkey PRIMARY KEY (id);


--
-- Name: client_token_kinds client_token_kinds_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_token_kinds
    ADD CONSTRAINT client_token_kinds_pkey PRIMARY KEY (id);


--
-- Name: client_token_statuses client_token_statuses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_token_statuses
    ADD CONSTRAINT client_token_statuses_pkey PRIMARY KEY (id);


--
-- Name: client_tokens client_tokens_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_tokens
    ADD CONSTRAINT client_tokens_pkey PRIMARY KEY (id);


--
-- Name: client_totp_ceremony_transactions client_totp_ceremony_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_totp_ceremony_transactions
    ADD CONSTRAINT client_totp_ceremony_transactions_pkey PRIMARY KEY (id);


--
-- Name: client_verifications client_verifications_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_verifications
    ADD CONSTRAINT client_verifications_pkey PRIMARY KEY (id);


--
-- Name: client_visa_bootstrap_tickets client_visa_bootstrap_tickets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_visa_bootstrap_tickets
    ADD CONSTRAINT client_visa_bootstrap_tickets_pkey PRIMARY KEY (parent_digest);


--
-- Name: client_visa_sensitive_admissions client_visa_sensitive_admissions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_visa_sensitive_admissions
    ADD CONSTRAINT client_visa_sensitive_admissions_pkey PRIMARY KEY (id);


--
-- Name: client_visa_social_link_admissions client_visa_social_link_admissions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_visa_social_link_admissions
    ADD CONSTRAINT client_visa_social_link_admissions_pkey PRIMARY KEY (id);


--
-- Name: identity_passkey_ceremony_candidates identity_passkey_ceremony_candidates_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.identity_passkey_ceremony_candidates
    ADD CONSTRAINT identity_passkey_ceremony_candidates_pkey PRIMARY KEY (id);


--
-- Name: identity_secret_credential_ceremony_candidates identity_secret_credential_ceremony_candidates_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.identity_secret_credential_ceremony_candidates
    ADD CONSTRAINT identity_secret_credential_ceremony_candidates_pkey PRIMARY KEY (id);


--
-- Name: identity_social_ceremony_candidates identity_social_ceremony_candidates_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.identity_social_ceremony_candidates
    ADD CONSTRAINT identity_social_ceremony_candidates_pkey PRIMARY KEY (id);


--
-- Name: identity_totp_ceremony_candidates identity_totp_ceremony_candidates_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.identity_totp_ceremony_candidates
    ADD CONSTRAINT identity_totp_ceremony_candidates_pkey PRIMARY KEY (id);


--
-- Name: logout_transactions logout_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.logout_transactions
    ADD CONSTRAINT logout_transactions_pkey PRIMARY KEY (id);


--
-- Name: op_app_authority_stop_causes op_app_authority_stop_causes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_causes
    ADD CONSTRAINT op_app_authority_stop_causes_pkey PRIMARY KEY (id);


--
-- Name: op_app_authority_stop_epoch_cutoffs op_app_authority_stop_epoch_cutoffs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_epoch_cutoffs
    ADD CONSTRAINT op_app_authority_stop_epoch_cutoffs_pkey PRIMARY KEY (id);


--
-- Name: op_app_authority_stop_grant_targets op_app_authority_stop_grant_targets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_grant_targets
    ADD CONSTRAINT op_app_authority_stop_grant_targets_pkey PRIMARY KEY (id);


--
-- Name: op_app_authority_stop_participant_statuses op_app_authority_stop_participant_statuses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_participant_statuses
    ADD CONSTRAINT op_app_authority_stop_participant_statuses_pkey PRIMARY KEY (id);


--
-- Name: op_app_authority_stop_participants op_app_authority_stop_participants_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_participants
    ADD CONSTRAINT op_app_authority_stop_participants_pkey PRIMARY KEY (id);


--
-- Name: op_app_authority_stop_root_targets op_app_authority_stop_root_targets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_root_targets
    ADD CONSTRAINT op_app_authority_stop_root_targets_pkey PRIMARY KEY (id);


--
-- Name: op_app_authority_stop_scopes op_app_authority_stop_scopes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_scopes
    ADD CONSTRAINT op_app_authority_stop_scopes_pkey PRIMARY KEY (id);


--
-- Name: op_app_authority_stops op_app_authority_stops_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stops
    ADD CONSTRAINT op_app_authority_stops_pkey PRIMARY KEY (id);


--
-- Name: op_app_governance_revocation_receipts op_app_governance_revocation_receipts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_governance_revocation_receipts
    ADD CONSTRAINT op_app_governance_revocation_receipts_pkey PRIMARY KEY (command_id);


--
-- Name: op_app_grant_logout_hints op_app_grant_logout_hints_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_grant_logout_hints
    ADD CONSTRAINT op_app_grant_logout_hints_pkey PRIMARY KEY (id);


--
-- Name: op_app_grants op_app_grants_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_grants
    ADD CONSTRAINT op_app_grants_pkey PRIMARY KEY (id);


--
-- Name: op_app_step_up_refresh_credentials op_app_step_up_refresh_credentials_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_step_up_refresh_credentials
    ADD CONSTRAINT op_app_step_up_refresh_credentials_pkey PRIMARY KEY (id);


--
-- Name: op_consumed_jtis op_consumed_jtis_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_consumed_jtis
    ADD CONSTRAINT op_consumed_jtis_pkey PRIMARY KEY (id);


--
-- Name: op_inbound_event_receipts op_inbound_event_receipts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_inbound_event_receipts
    ADD CONSTRAINT op_inbound_event_receipts_pkey PRIMARY KEY (id);


--
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (version);


--
-- Name: security_consumed_jtis security_consumed_jtis_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.security_consumed_jtis
    ADD CONSTRAINT security_consumed_jtis_pkey PRIMARY KEY (id);


--
-- Name: security_one_time_reveals security_one_time_reveals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.security_one_time_reveals
    ADD CONSTRAINT security_one_time_reveals_pkey PRIMARY KEY (id);


--
-- Name: turnstile_replays turnstile_replays_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.turnstile_replays
    ADD CONSTRAINT turnstile_replays_pkey PRIMARY KEY (id);


--
-- Name: client_email_otp_original_bootstrap; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX client_email_otp_original_bootstrap ON public.client_email_ceremony_transactions USING btree (bootstrap_ceremony_transaction_ref);


--
-- Name: idx_active_op_app_grant_per_device_session; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_active_op_app_grant_per_device_session ON public.op_app_grants USING btree (device_session_id, oidc_client_id) WHERE (revoked_at IS NULL);


--
-- Name: idx_client_admission_active_oidc_purpose; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_admission_active_oidc_purpose ON public.client_auth_admission_bindings USING btree (authorization_transaction_id, purpose) WHERE ((authorization_transaction_id IS NOT NULL) AND (status_id = ANY (ARRAY[(10)::bigint, (20)::bigint, (30)::bigint])));


--
-- Name: idx_client_admission_active_step_purpose; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_admission_active_step_purpose ON public.client_auth_admission_bindings USING btree (step_up_ceremony_transaction_id, purpose) WHERE ((step_up_ceremony_transaction_id IS NOT NULL) AND (status_id = ANY (ARRAY[(10)::bigint, (20)::bigint, (30)::bigint])));


--
-- Name: idx_client_admission_bindings_auth_session; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_admission_bindings_auth_session ON public.client_auth_admission_bindings USING btree (auth_ceremony_session_id) WHERE (auth_ceremony_session_id IS NOT NULL);


--
-- Name: idx_client_auth_admission_bindings_base_token; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_auth_admission_bindings_base_token ON public.client_auth_admission_bindings USING btree (base_token_id);


--
-- Name: idx_client_auth_bootstrap_tickets_expiry; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_auth_bootstrap_tickets_expiry ON public.client_auth_bootstrap_tickets USING btree (expires_at);


--
-- Name: idx_client_auth_bootstrap_tickets_parent_transaction; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_auth_bootstrap_tickets_parent_transaction ON public.client_auth_bootstrap_tickets USING btree (parent_transaction_id);


--
-- Name: idx_client_auth_bootstrap_tickets_ticket_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_auth_bootstrap_tickets_ticket_digest ON public.client_auth_bootstrap_tickets USING btree (ticket_digest);


--
-- Name: idx_client_auth_ceremony_sessions_state_parent; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_auth_ceremony_sessions_state_parent ON public.client_auth_ceremony_sessions USING btree (authorization_transaction_ref) WHERE ((authorization_transaction_ref IS NOT NULL) AND (status_id <> ALL (ARRAY[(92)::bigint, (93)::bigint])));


--
-- Name: idx_client_dpop_proof_states_jkt_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_dpop_proof_states_jkt_jti ON public.client_dpop_proof_states USING btree (jkt, jti) WHERE ((jti IS NOT NULL) AND (jkt IS NOT NULL));


--
-- Name: idx_client_oidc_authorization_codes_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_oidc_authorization_codes_digest ON public.client_oidc_authorization_codes USING btree (code_digest);


--
-- Name: idx_client_oidc_authorization_codes_expiry; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_oidc_authorization_codes_expiry ON public.client_oidc_authorization_codes USING btree (expires_at);


--
-- Name: idx_client_oidc_par_receipts_expiry; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_oidc_par_receipts_expiry ON public.client_oidc_par_receipts USING btree (expires_at);


--
-- Name: idx_client_oidc_par_receipts_transaction; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_oidc_par_receipts_transaction ON public.client_oidc_par_receipts USING btree (transaction_id);


--
-- Name: idx_client_oidc_pkce_on_transaction; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_oidc_pkce_on_transaction ON public.client_oidc_authorization_pkce_challenges USING btree (oidc_authorization_transaction_id);


--
-- Name: idx_client_oidc_pushed_requests_expiry; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_oidc_pushed_requests_expiry ON public.client_oidc_pushed_requests USING btree (expires_at);


--
-- Name: idx_client_resolution_open_parent; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_resolution_open_parent ON public.client_session_limit_resolution_transactions USING btree (sign_in_flow_id) WHERE (state_id = ANY (ARRAY[(10)::bigint, (20)::bigint]));


--
-- Name: idx_client_resolution_waiting_actor; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_resolution_waiting_actor ON public.client_session_limit_resolution_transactions USING btree (actor_ref) WHERE (waiting_slot = 1);


--
-- Name: idx_client_sensitive_attach_admission; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_sensitive_attach_admission ON public.client_sensitive_admission_attachments USING btree (sensitive_admission_id);


--
-- Name: idx_client_sensitive_attach_confirmation; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_sensitive_attach_confirmation ON public.client_sensitive_admission_attachments USING btree (confirmation_ref);


--
-- Name: idx_client_sensitive_attach_session; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_sensitive_attach_session ON public.client_sensitive_admission_attachments USING btree (auth_ceremony_session_digest);


--
-- Name: idx_client_sensitive_audit_attempt_delivered; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_sensitive_audit_attempt_delivered ON public.client_sensitive_admission_audit_attempts USING btree (outbox_id) WHERE ((outcome)::text = 'delivered'::text);


--
-- Name: idx_client_sensitive_audit_attempt_number; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_sensitive_audit_attempt_number ON public.client_sensitive_admission_audit_attempts USING btree (outbox_id, attempt_number);


--
-- Name: idx_client_sensitive_audit_context; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_sensitive_audit_context ON public.client_sensitive_admission_audit_outboxes USING btree (context_ref);


--
-- Name: idx_client_sensitive_audit_delivery; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_sensitive_audit_delivery ON public.client_sensitive_admission_audit_outboxes USING btree (delivery_state_id);


--
-- Name: idx_client_sensitive_audit_uuid; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_sensitive_audit_uuid ON public.client_sensitive_admission_audit_outboxes USING btree (event_uuid);


--
-- Name: idx_client_sensitive_confirm_admission; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_sensitive_confirm_admission ON public.client_sensitive_admission_confirmations USING btree (sensitive_admission_id);


--
-- Name: idx_client_sensitive_redeem_admission; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_sensitive_redeem_admission ON public.client_sensitive_admission_redemptions USING btree (sensitive_admission_id);


--
-- Name: idx_client_sensitive_redeem_ceremony; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_sensitive_redeem_ceremony ON public.client_sensitive_admission_redemptions USING btree (ceremony_ref);


--
-- Name: idx_client_sensitive_session_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_sensitive_session_digest ON public.client_sensitive_admission_sessions USING btree (sid_digest);


--
-- Name: idx_client_sensitive_session_phase; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_sensitive_session_phase ON public.client_sensitive_admission_sessions USING btree (sensitive_admission_id, phase);


--
-- Name: idx_client_session_limit_resolution_on_oidc_tx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_session_limit_resolution_on_oidc_tx ON public.client_session_limit_resolution_transactions USING btree (oidc_authorization_transaction_id);


--
-- Name: idx_client_signup_one_in_progress_per_admission; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_signup_one_in_progress_per_admission ON public.client_sign_up_flows USING btree (auth_admission_binding_id) WHERE (status_id = ANY (ARRAY[(10)::bigint, (20)::bigint, (30)::bigint, (35)::bigint, (36)::bigint, (38)::bigint, (40)::bigint, (60)::bigint]));

CREATE INDEX idx_client_sign_in_flow_auth_admission ON public.client_sign_in_flows USING btree (auth_admission_binding_id);

CREATE UNIQUE INDEX idx_client_sign_in_one_active_per_admission ON public.client_sign_in_flows USING btree (auth_admission_binding_id) WHERE (state_id = ANY (ARRAY[(10)::bigint, (20)::bigint, (40)::bigint, (50)::bigint, (60)::bigint, (65)::bigint]));


--
-- Name: idx_client_step_up_audit_attempts_delivered; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_step_up_audit_attempts_delivered ON public.client_step_up_audit_outbox_attempts USING btree (outbox_id) WHERE ((outcome)::text = 'delivered'::text);


--
-- Name: idx_client_step_up_audit_attempts_number; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_step_up_audit_attempts_number ON public.client_step_up_audit_outbox_attempts USING btree (outbox_id, attempt_number);


--
-- Name: idx_client_step_up_audit_outboxes_event_uuid; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_step_up_audit_outboxes_event_uuid ON public.client_step_up_audit_outboxes USING btree (event_uuid);


--
-- Name: idx_client_step_up_audit_outboxes_rejected; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_step_up_audit_outboxes_rejected ON public.client_step_up_audit_outboxes USING btree (realm, client_id, context_ref, reason_code) WHERE ((event_type)::text = 'step_up.attempt_rejected'::text);


--
-- Name: idx_client_step_up_commits_context_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_step_up_commits_context_ref ON public.client_step_up_commits USING btree (context_ref);


--
-- Name: idx_client_step_up_commits_root_time; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_step_up_commits_root_time ON public.client_step_up_commits USING btree (root_token_id, committed_at);


--
-- Name: idx_client_step_up_context_transitions_owner_to; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_step_up_context_transitions_owner_to ON public.client_step_up_context_transitions USING btree (owner_id, to_state_id);


--
-- Name: idx_client_step_up_contexts_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_step_up_contexts_public_id ON public.client_step_up_contexts USING btree (public_id);


--
-- Name: idx_client_visa_admission_binding; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_visa_admission_binding ON public.client_visa_sensitive_admissions USING btree (auth_admission_binding_id);


--
-- Name: idx_client_visa_admission_oidc; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_visa_admission_oidc ON public.client_visa_sensitive_admissions USING btree (oidc_authorization_transaction_id);


--
-- Name: idx_client_visa_admission_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_visa_admission_ref ON public.client_visa_sensitive_admissions USING btree (public_ref);


--
-- Name: idx_client_visa_admission_rp_session; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_visa_admission_rp_session ON public.client_visa_sensitive_admissions USING btree (rp_session_ref, status);


--
-- Name: idx_client_visa_admission_ticket; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_visa_admission_ticket ON public.client_visa_sensitive_admissions USING btree (step_up_ceremony_transaction_id);


--
-- Name: idx_client_visa_bootstrap_tickets_expiry; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_visa_bootstrap_tickets_expiry ON public.client_visa_bootstrap_tickets USING btree (expires_at);


--
-- Name: idx_client_visa_bootstrap_tickets_ticket_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_visa_bootstrap_tickets_ticket_digest ON public.client_visa_bootstrap_tickets USING btree (ticket_digest);


--
-- Name: idx_client_visa_social_admission_binding; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_visa_social_admission_binding ON public.client_visa_social_link_admissions USING btree (auth_admission_binding_id);


--
-- Name: idx_client_visa_social_admission_oidc; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_visa_social_admission_oidc ON public.client_visa_social_link_admissions USING btree (oidc_authorization_transaction_id);


--
-- Name: idx_client_visa_social_admission_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_visa_social_admission_ref ON public.client_visa_social_link_admissions USING btree (public_ref);


--
-- Name: idx_client_visa_social_admission_rp_session; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_visa_social_admission_rp_session ON public.client_visa_social_link_admissions USING btree (rp_session_ref, status);


--
-- Name: idx_client_visa_social_admission_social_tx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_visa_social_admission_social_tx ON public.client_visa_social_link_admissions USING btree (social_ceremony_transaction_id);


--
-- Name: idx_client_visa_social_admission_ticket; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_client_visa_social_admission_ticket ON public.client_visa_social_link_admissions USING btree (step_up_ceremony_transaction_id);


--
-- Name: idx_on_actor_ref_session_ref_1470aaddcc; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_actor_ref_session_ref_1470aaddcc ON public.client_secret_credential_ceremony_transactions USING btree (actor_ref, session_ref);


--
-- Name: idx_on_actor_ref_session_ref_334fbe1b51; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_actor_ref_session_ref_334fbe1b51 ON public.client_passkey_ceremony_transactions USING btree (actor_ref, session_ref);


--
-- Name: idx_on_actor_ref_session_ref_479aea5d5e; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_actor_ref_session_ref_479aea5d5e ON public.identity_social_ceremony_candidates USING btree (actor_ref, session_ref);


--
-- Name: idx_on_actor_ref_session_ref_4f24c7001d; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_actor_ref_session_ref_4f24c7001d ON public.client_step_up_ceremony_transactions USING btree (actor_ref, session_ref);


--
-- Name: idx_on_actor_ref_session_ref_5df22d9da8; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_actor_ref_session_ref_5df22d9da8 ON public.identity_totp_ceremony_candidates USING btree (actor_ref, session_ref);


--
-- Name: idx_on_actor_ref_session_ref_736426585a; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_actor_ref_session_ref_736426585a ON public.identity_secret_credential_ceremony_candidates USING btree (actor_ref, session_ref);


--
-- Name: idx_on_actor_ref_session_ref_7d958a782d; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_actor_ref_session_ref_7d958a782d ON public.client_email_ceremony_transactions USING btree (actor_ref, session_ref);


--
-- Name: idx_on_actor_ref_session_ref_b5b014c24f; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_actor_ref_session_ref_b5b014c24f ON public.client_social_ceremony_transactions USING btree (actor_ref, session_ref);


--
-- Name: idx_on_actor_ref_session_ref_e19ee6ad85; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_actor_ref_session_ref_e19ee6ad85 ON public.client_telephone_ceremony_transactions USING btree (actor_ref, session_ref);


--
-- Name: idx_on_actor_ref_session_ref_e256c5d4a6; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_actor_ref_session_ref_e256c5d4a6 ON public.client_totp_ceremony_transactions USING btree (actor_ref, session_ref);


--
-- Name: idx_on_authorization_transaction_id_94039c88f7; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_authorization_transaction_id_94039c88f7 ON public.base_sign_in_reservations USING btree (authorization_transaction_id);


--
-- Name: idx_on_authorization_transaction_id_fae368c6b4; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_authorization_transaction_id_fae368c6b4 ON public.client_oidc_sign_toggle_references USING btree (authorization_transaction_id);


--
-- Name: idx_on_cancellation_handoff_digest_0854d61a10; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_cancellation_handoff_digest_0854d61a10 ON public.client_step_up_ceremony_transactions USING btree (cancellation_handoff_digest);


--
-- Name: idx_on_cancellation_handoff_digest_5816193fc7; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_cancellation_handoff_digest_5816193fc7 ON public.client_oidc_authorization_transactions USING btree (cancellation_handoff_digest);


--
-- Name: idx_on_cancellation_handoff_ref_15a289d5f5; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_cancellation_handoff_ref_15a289d5f5 ON public.client_step_up_ceremony_transactions USING btree (cancellation_handoff_ref);


--
-- Name: idx_on_cancellation_handoff_ref_b7a59d357a; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_cancellation_handoff_ref_b7a59d357a ON public.client_oidc_authorization_transactions USING btree (cancellation_handoff_ref);


--
-- Name: idx_on_challenge_digest_84445da7db; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_challenge_digest_84445da7db ON public.client_session_limit_resolution_transactions USING btree (challenge_digest);


--
-- Name: idx_on_cleanup_status_id_purge_eligible_at_ca14322ea0; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_cleanup_status_id_purge_eligible_at_ca14322ea0 ON public.client_sign_up_flows USING btree (cleanup_status_id, purge_eligible_at);


--
-- Name: idx_on_client_id_login_challenge_8f71e56454; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_client_id_login_challenge_8f71e56454 ON public.client_oidc_authorization_transactions USING btree (client_id, login_challenge);


--
-- Name: idx_on_credential_public_id_148fd60d04; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_credential_public_id_148fd60d04 ON public.client_emergency_sign_in_operations USING btree (credential_public_id);


--
-- Name: idx_on_evidence_state_id_99317b0cc8; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_evidence_state_id_99317b0cc8 ON public.client_step_up_ceremony_transactions USING btree (evidence_state_id);


--
-- Name: idx_on_expires_at_6a705a7bb7; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_expires_at_6a705a7bb7 ON public.client_secret_credential_ceremony_transactions USING btree (expires_at);


--
-- Name: idx_on_expires_at_e4a78ab552; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_expires_at_e4a78ab552 ON public.client_session_limit_resolution_transactions USING btree (expires_at);


--
-- Name: idx_on_expires_at_efa074713c; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_expires_at_efa074713c ON public.identity_secret_credential_ceremony_candidates USING btree (expires_at);


--
-- Name: idx_on_grant_id_expires_at_3a1bbc0ea3; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_grant_id_expires_at_3a1bbc0ea3 ON public.op_app_step_up_refresh_credentials USING btree (grant_id, expires_at);


--
-- Name: idx_on_grant_id_verifier_digest_a7459ce3fd; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_grant_id_verifier_digest_a7459ce3fd ON public.op_app_step_up_refresh_credentials USING btree (grant_id, verifier_digest);


--
-- Name: idx_on_grant_jti_58e101b1d8; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_grant_jti_58e101b1d8 ON public.client_secret_credential_ceremony_transactions USING btree (grant_jti);


--
-- Name: idx_on_login_challenge_91d464d261; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_login_challenge_91d464d261 ON public.client_oidc_authorization_transactions USING btree (login_challenge);


--
-- Name: idx_on_oidc_authorization_transaction_id_fa9f92a9de; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_oidc_authorization_transaction_id_fa9f92a9de ON public.client_step_up_contexts USING btree (oidc_authorization_transaction_id);


--
-- Name: idx_on_provider_provider_subject_digest_8b462593cd; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_provider_provider_subject_digest_8b462593cd ON public.client_social_ceremony_transactions USING btree (provider, provider_subject_digest);


--
-- Name: idx_on_purpose_issuer_jti_digest_b22183f7af; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_purpose_issuer_jti_digest_b22183f7af ON public.security_consumed_jtis USING btree (purpose, issuer, jti_digest);


--
-- Name: idx_on_result_jti_b20b4e2f25; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_result_jti_b20b4e2f25 ON public.client_secret_credential_ceremony_transactions USING btree (result_jti) WHERE (result_jti IS NOT NULL);


--
-- Name: idx_on_secret_sign_in_flow_id_5c5b1ba175; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_secret_sign_in_flow_id_5c5b1ba175 ON public.client_oidc_authorization_transactions USING btree (secret_sign_in_flow_id);


--
-- Name: idx_on_status_id_next_attempt_at_78775ebdc9; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_status_id_next_attempt_at_78775ebdc9 ON public.op_app_authority_stop_participants USING btree (status_id, next_attempt_at);


--
-- Name: idx_on_step_up_ceremony_transaction_id_79bba87423; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_step_up_ceremony_transaction_id_79bba87423 ON public.client_oidc_step_up_bindings USING btree (step_up_ceremony_transaction_id);


--
-- Name: idx_on_step_up_ceremony_transaction_ref_1dac192657; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_step_up_ceremony_transaction_ref_1dac192657 ON public.client_totp_ceremony_transactions USING btree (step_up_ceremony_transaction_ref);


--
-- Name: idx_on_step_up_ceremony_transaction_ref_5dbe753227; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_step_up_ceremony_transaction_ref_5dbe753227 ON public.identity_totp_ceremony_candidates USING btree (step_up_ceremony_transaction_ref);


--
-- Name: idx_on_step_up_ceremony_transaction_ref_753ef10546; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_step_up_ceremony_transaction_ref_753ef10546 ON public.identity_passkey_ceremony_candidates USING btree (step_up_ceremony_transaction_ref);


--
-- Name: idx_on_step_up_ceremony_transaction_ref_7bec716b5b; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_step_up_ceremony_transaction_ref_7bec716b5b ON public.client_step_up_sessions USING btree (step_up_ceremony_transaction_ref);


--
-- Name: idx_on_step_up_ceremony_transaction_ref_d63907f9e6; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_step_up_ceremony_transaction_ref_d63907f9e6 ON public.client_passkey_ceremony_transactions USING btree (step_up_ceremony_transaction_ref);


--
-- Name: idx_on_stop_id_grant_id_2b3b703bbe; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_stop_id_grant_id_2b3b703bbe ON public.op_app_authority_stop_participants USING btree (stop_id, grant_id);


--
-- Name: idx_on_stop_id_grant_id_ca8fee31d2; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_stop_id_grant_id_ca8fee31d2 ON public.op_app_authority_stop_grant_targets USING btree (stop_id, grant_id);


--
-- Name: idx_on_stop_id_root_id_1e61df03be; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_stop_id_root_id_1e61df03be ON public.op_app_authority_stop_root_targets USING btree (stop_id, root_id);


--
-- Name: idx_on_subject_ref_state_deadline_at_4f0077ad74; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_subject_ref_state_deadline_at_4f0077ad74 ON public.base_sign_in_reservations USING btree (subject_ref, state, deadline_at);


--
-- Name: idx_on_transaction_id_b63311dbbc; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_transaction_id_b63311dbbc ON public.client_secret_credential_ceremony_transactions USING btree (transaction_id);


--
-- Name: idx_on_transaction_id_operation_5fc247d5b7; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_transaction_id_operation_5fc247d5b7 ON public.identity_secret_credential_ceremony_candidates USING btree (transaction_id, operation);


--
-- Name: idx_on_transaction_id_operation_b010ccabdf; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_transaction_id_operation_b010ccabdf ON public.identity_social_ceremony_candidates USING btree (transaction_id, operation);


--
-- Name: idx_op_app_consumed_jtis_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_op_app_consumed_jtis_expires_at ON public.op_consumed_jtis USING btree (expires_at);


--
-- Name: idx_op_app_consumed_jtis_scope; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_op_app_consumed_jtis_scope ON public.op_consumed_jtis USING btree (purpose, issuer, realm, client_id, jti_digest);


--
-- Name: idx_op_app_inbound_event_receipts_identity; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_op_app_inbound_event_receipts_identity ON public.op_inbound_event_receipts USING btree (event_id, issuer, realm, client_id);


--
-- Name: index_base_pending_prior_revocations; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_base_pending_prior_revocations ON public.base_sign_in_prior_revocations USING btree (reservation_id, prior_root_session_id);


--
-- Name: index_base_sign_in_activation_credentials_on_activation_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_base_sign_in_activation_credentials_on_activation_id ON public.base_sign_in_activation_credentials USING btree (activation_id);


--
-- Name: index_base_sign_in_activation_credentials_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_base_sign_in_activation_credentials_on_expires_at ON public.base_sign_in_activation_credentials USING btree (expires_at);


--
-- Name: index_base_sign_in_activations_on_completion_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_base_sign_in_activations_on_completion_id ON public.base_sign_in_activations USING btree (completion_id);


--
-- Name: index_base_sign_in_activations_on_reservation_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_base_sign_in_activations_on_reservation_id ON public.base_sign_in_activations USING btree (reservation_id);


--
-- Name: index_base_sign_in_activations_on_root_session_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_base_sign_in_activations_on_root_session_id ON public.base_sign_in_activations USING btree (root_session_id);


--
-- Name: index_base_sign_in_cookie_deliveries_on_activation_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_base_sign_in_cookie_deliveries_on_activation_id ON public.base_sign_in_cookie_deliveries USING btree (activation_id);


--
-- Name: index_base_sign_in_cookie_deliveries_on_locator_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_base_sign_in_cookie_deliveries_on_locator_digest ON public.base_sign_in_cookie_deliveries USING btree (locator_digest);


--
-- Name: index_base_sign_in_cookie_delivery_consumptions_on_delivery_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_base_sign_in_cookie_delivery_consumptions_on_delivery_id ON public.base_sign_in_cookie_delivery_consumptions USING btree (delivery_id);


--
-- Name: index_base_sign_in_prior_revocations_on_reservation_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_base_sign_in_prior_revocations_on_reservation_id ON public.base_sign_in_prior_revocations USING btree (reservation_id);


--
-- Name: index_base_sign_in_reservations_on_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_base_sign_in_reservations_on_public_id ON public.base_sign_in_reservations USING btree (public_id);


--
-- Name: index_base_sign_in_reservations_on_state_and_deadline_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_base_sign_in_reservations_on_state_and_deadline_at ON public.base_sign_in_reservations USING btree (state, deadline_at);


--
-- Name: index_client_auth_admission_bindings_on_confirmation_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_auth_admission_bindings_on_confirmation_ref ON public.client_auth_admission_bindings USING btree (confirmation_ref) WHERE (confirmation_ref IS NOT NULL);


--
-- Name: index_client_auth_admission_bindings_on_entry_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_auth_admission_bindings_on_entry_ref ON public.client_auth_admission_bindings USING btree (entry_ref);


--
-- Name: index_client_auth_admission_bindings_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_auth_admission_bindings_on_expires_at ON public.client_auth_admission_bindings USING btree (expires_at);


--
-- Name: index_client_auth_admission_bindings_on_status_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_auth_admission_bindings_on_status_id ON public.client_auth_admission_bindings USING btree (status_id);


--
-- Name: index_client_auth_ceremony_sessions_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_auth_ceremony_sessions_on_expires_at ON public.client_auth_ceremony_sessions USING btree (expires_at);


--
-- Name: index_client_auth_ceremony_sessions_on_revoked_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_auth_ceremony_sessions_on_revoked_at ON public.client_auth_ceremony_sessions USING btree (revoked_at);


--
-- Name: index_client_auth_ceremony_sessions_on_sid_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_auth_ceremony_sessions_on_sid_digest ON public.client_auth_ceremony_sessions USING btree (sid_digest);


--
-- Name: index_client_auth_ceremony_sessions_on_status_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_auth_ceremony_sessions_on_status_id ON public.client_auth_ceremony_sessions USING btree (status_id);


--
-- Name: index_client_device_sessions_on_current_refresh_token_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_device_sessions_on_current_refresh_token_id ON public.client_device_sessions USING btree (current_refresh_token_id);


--
-- Name: index_client_device_sessions_on_dbsc_session_id_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_device_sessions_on_dbsc_session_id_digest ON public.client_device_sessions USING btree (dbsc_session_id_digest);


--
-- Name: index_client_device_sessions_on_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_device_sessions_on_public_id ON public.client_device_sessions USING btree (public_id);


--
-- Name: index_client_device_sessions_on_refresh_token_family_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_device_sessions_on_refresh_token_family_id ON public.client_device_sessions USING btree (refresh_token_family_id);


--
-- Name: index_client_device_sessions_on_revoked_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_device_sessions_on_revoked_at ON public.client_device_sessions USING btree (revoked_at);


--
-- Name: index_client_device_sessions_on_subject_public_id_and_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_device_sessions_on_subject_public_id_and_id ON public.client_device_sessions USING btree (subject_public_id, id);


--
-- Name: index_client_dpop_proof_states_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_dpop_proof_states_on_expires_at ON public.client_dpop_proof_states USING btree (expires_at);


--
-- Name: index_client_dpop_proof_states_on_nonce; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_dpop_proof_states_on_nonce ON public.client_dpop_proof_states USING btree (nonce) WHERE (nonce IS NOT NULL);


--
-- Name: index_client_email_ceremony_transactions_on_evp_nonce_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_email_ceremony_transactions_on_evp_nonce_digest ON public.client_email_ceremony_transactions USING btree (evp_nonce_digest) WHERE (evp_nonce_digest IS NOT NULL);


--
-- Name: index_client_email_ceremony_transactions_on_evp_token_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_email_ceremony_transactions_on_evp_token_digest ON public.client_email_ceremony_transactions USING btree (evp_token_digest) WHERE (evp_token_digest IS NOT NULL);


--
-- Name: index_client_email_ceremony_transactions_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_email_ceremony_transactions_on_expires_at ON public.client_email_ceremony_transactions USING btree (expires_at);


--
-- Name: index_client_email_ceremony_transactions_on_grant_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_email_ceremony_transactions_on_grant_jti ON public.client_email_ceremony_transactions USING btree (grant_jti);


--
-- Name: index_client_email_ceremony_transactions_on_result_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_email_ceremony_transactions_on_result_jti ON public.client_email_ceremony_transactions USING btree (result_jti) WHERE (result_jti IS NOT NULL);


--
-- Name: index_client_email_ceremony_transactions_on_transaction_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_email_ceremony_transactions_on_transaction_id ON public.client_email_ceremony_transactions USING btree (transaction_id);


--
-- Name: index_client_emergency_sign_in_operations_on_client_token_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_emergency_sign_in_operations_on_client_token_id ON public.client_emergency_sign_in_operations USING btree (client_token_id);


--
-- Name: index_client_emergency_sign_in_operations_on_operation_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_emergency_sign_in_operations_on_operation_id ON public.client_emergency_sign_in_operations USING btree (operation_id);


--
-- Name: index_client_first_totp_enrollments_on_attempt_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_first_totp_enrollments_on_attempt_digest ON public.client_first_totp_enrollments USING btree (attempt_digest);


--
-- Name: index_client_first_totp_enrollments_on_browser_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_first_totp_enrollments_on_browser_digest ON public.client_first_totp_enrollments USING btree (browser_digest);


--
-- Name: index_client_first_totp_enrollments_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_first_totp_enrollments_on_expires_at ON public.client_first_totp_enrollments USING btree (expires_at);


--
-- Name: index_client_oauth_callback_states_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_oauth_callback_states_on_expires_at ON public.client_oauth_callback_states USING btree (expires_at);


--
-- Name: index_client_oauth_callback_states_on_state_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_oauth_callback_states_on_state_digest ON public.client_oauth_callback_states USING btree (state_digest);


--
-- Name: index_client_oidc_authorization_transactions_on_status_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_oidc_authorization_transactions_on_status_id ON public.client_oidc_authorization_transactions USING btree (status_id);


--
-- Name: index_client_oidc_authorization_transactions_on_transaction_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_oidc_authorization_transactions_on_transaction_id ON public.client_oidc_authorization_transactions USING btree (transaction_id);


--
-- Name: index_client_oidc_connections_on_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_oidc_connections_on_public_id ON public.client_oidc_connections USING btree (public_id);


--
-- Name: index_client_oidc_connections_on_user_id_and_client_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_oidc_connections_on_user_id_and_client_id ON public.client_oidc_connections USING btree (user_id, client_id);


--
-- Name: index_client_oidc_session_resolutions_on_admission_binding_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_oidc_session_resolutions_on_admission_binding_id ON public.client_oidc_session_resolutions USING btree (admission_binding_id);


--
-- Name: index_client_oidc_session_resolutions_on_transaction_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_oidc_session_resolutions_on_transaction_id ON public.client_oidc_session_resolutions USING btree (transaction_id);


--
-- Name: index_client_oidc_sign_toggle_references_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_oidc_sign_toggle_references_on_expires_at ON public.client_oidc_sign_toggle_references USING btree (expires_at);


--
-- Name: index_client_oidc_step_up_bindings_on_grant_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_oidc_step_up_bindings_on_grant_id ON public.client_oidc_step_up_bindings USING btree (grant_id);


--
-- Name: index_client_passkey_ceremony_transactions_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_passkey_ceremony_transactions_on_expires_at ON public.client_passkey_ceremony_transactions USING btree (expires_at);


--
-- Name: index_client_passkey_ceremony_transactions_on_grant_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_passkey_ceremony_transactions_on_grant_jti ON public.client_passkey_ceremony_transactions USING btree (grant_jti);


--
-- Name: index_client_passkey_ceremony_transactions_on_result_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_passkey_ceremony_transactions_on_result_jti ON public.client_passkey_ceremony_transactions USING btree (result_jti) WHERE (result_jti IS NOT NULL);


--
-- Name: index_client_passkey_ceremony_transactions_on_transaction_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_passkey_ceremony_transactions_on_transaction_id ON public.client_passkey_ceremony_transactions USING btree (transaction_id);


--
-- Name: index_client_secret_sign_in_receipts_on_credential_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_secret_sign_in_receipts_on_credential_ref ON public.client_secret_sign_in_receipts USING btree (credential_ref);


--
-- Name: index_client_secret_sign_in_receipts_on_operation_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_secret_sign_in_receipts_on_operation_id ON public.client_secret_sign_in_receipts USING btree (operation_id);


--
-- Name: index_client_secret_sign_in_receipts_on_root_token_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_secret_sign_in_receipts_on_root_token_ref ON public.client_secret_sign_in_receipts USING btree (root_token_ref);


--
-- Name: index_client_secret_sign_in_receipts_on_sign_in_flow_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_secret_sign_in_receipts_on_sign_in_flow_id ON public.client_secret_sign_in_receipts USING btree (sign_in_flow_id);


--
-- Name: index_client_sensitive_admissions_on_public_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_sensitive_admissions_on_public_ref ON public.client_sensitive_admissions USING btree (public_ref);


--
-- Name: index_client_sensitive_admissions_on_secret_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_sensitive_admissions_on_secret_digest ON public.client_sensitive_admissions USING btree (secret_digest);


--
-- Name: index_client_session_limit_resolution_transactions_on_state_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_session_limit_resolution_transactions_on_state_id ON public.client_session_limit_resolution_transactions USING btree (state_id);


--
-- Name: index_client_sign_in_flows_on_discard_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_in_flows_on_discard_at ON public.client_sign_in_flows USING btree (discard_at);


--
-- Name: index_client_sign_in_flows_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_in_flows_on_expires_at ON public.client_sign_in_flows USING btree (expires_at);


--
-- Name: index_client_sign_in_flows_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_in_flows_on_principal_id ON public.client_sign_in_flows USING btree (principal_id);


--
-- Name: index_client_sign_in_flows_on_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_sign_in_flows_on_public_id ON public.client_sign_in_flows USING btree (public_id);


--
-- Name: index_client_sign_in_flows_on_result_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_sign_in_flows_on_result_digest ON public.client_sign_in_flows USING btree (result_digest);


--
-- Name: index_client_sign_in_flows_on_selected_persona_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_in_flows_on_selected_persona_id ON public.client_sign_in_flows USING btree (selected_persona_id);


--
-- Name: index_client_sign_in_flows_on_selected_region_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_in_flows_on_selected_region_id ON public.client_sign_in_flows USING btree (selected_region_id);


--
-- Name: index_client_sign_in_flows_on_state_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_in_flows_on_state_id ON public.client_sign_in_flows USING btree (state_id);


--
-- Name: index_client_sign_in_flows_on_token_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_in_flows_on_token_id ON public.client_sign_in_flows USING btree (token_id);


--
-- Name: index_client_sign_in_flows_on_token_id_unique; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_sign_in_flows_on_token_id_unique ON public.client_sign_in_flows USING btree (token_id) WHERE (token_id IS NOT NULL);


--
-- Name: index_client_sign_up_flows_on_discard_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_up_flows_on_discard_at ON public.client_sign_up_flows USING btree (discard_at);


--
-- Name: index_client_sign_up_flows_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_up_flows_on_expires_at ON public.client_sign_up_flows USING btree (expires_at);


--
-- Name: index_client_sign_up_flows_on_pending_contact_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_up_flows_on_pending_contact_id ON public.client_sign_up_flows USING btree (pending_contact_id);


--
-- Name: index_client_sign_up_flows_on_pending_passkey_registration_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_up_flows_on_pending_passkey_registration_id ON public.client_sign_up_flows USING btree (pending_passkey_registration_id);


--
-- Name: index_client_sign_up_flows_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_up_flows_on_principal_id ON public.client_sign_up_flows USING btree (principal_id);


--
-- Name: index_client_sign_up_flows_on_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_sign_up_flows_on_public_id ON public.client_sign_up_flows USING btree (public_id);


--
-- Name: index_client_sign_up_flows_on_result_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_sign_up_flows_on_result_digest ON public.client_sign_up_flows USING btree (result_digest);


--
-- Name: index_client_sign_up_flows_on_state; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_up_flows_on_state ON public.client_sign_up_flows USING btree (state);


--
-- Name: index_client_sign_up_flows_on_status_id_and_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_up_flows_on_status_id_and_expires_at ON public.client_sign_up_flows USING btree (status_id, expires_at);


--
-- Name: index_client_sign_up_flows_on_token_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_sign_up_flows_on_token_id ON public.client_sign_up_flows USING btree (token_id);


--
-- Name: index_client_social_ceremony_transactions_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_social_ceremony_transactions_on_expires_at ON public.client_social_ceremony_transactions USING btree (expires_at);


--
-- Name: index_client_social_ceremony_transactions_on_grant_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_social_ceremony_transactions_on_grant_jti ON public.client_social_ceremony_transactions USING btree (grant_jti);


--
-- Name: index_client_social_ceremony_transactions_on_result_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_social_ceremony_transactions_on_result_jti ON public.client_social_ceremony_transactions USING btree (result_jti) WHERE (result_jti IS NOT NULL);


--
-- Name: index_client_social_ceremony_transactions_on_transaction_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_social_ceremony_transactions_on_transaction_id ON public.client_social_ceremony_transactions USING btree (transaction_id);


--
-- Name: index_client_step_up_audit_outboxes_on_delivery_state_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_step_up_audit_outboxes_on_delivery_state_id ON public.client_step_up_audit_outboxes USING btree (delivery_state_id);


--
-- Name: index_client_step_up_ceremony_transactions_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_step_up_ceremony_transactions_on_expires_at ON public.client_step_up_ceremony_transactions USING btree (expires_at);


--
-- Name: index_client_step_up_ceremony_transactions_on_grant_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_step_up_ceremony_transactions_on_grant_jti ON public.client_step_up_ceremony_transactions USING btree (grant_jti);


--
-- Name: index_client_step_up_ceremony_transactions_on_required_scope; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_step_up_ceremony_transactions_on_required_scope ON public.client_step_up_ceremony_transactions USING btree (required_scope);


--
-- Name: index_client_step_up_ceremony_transactions_on_result_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_step_up_ceremony_transactions_on_result_digest ON public.client_step_up_ceremony_transactions USING btree (result_digest);


--
-- Name: index_client_step_up_ceremony_transactions_on_result_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_step_up_ceremony_transactions_on_result_jti ON public.client_step_up_ceremony_transactions USING btree (result_jti) WHERE (result_jti IS NOT NULL);


--
-- Name: index_client_step_up_ceremony_transactions_on_transaction_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_step_up_ceremony_transactions_on_transaction_id ON public.client_step_up_ceremony_transactions USING btree (transaction_id);


--
-- Name: index_client_step_up_commits_on_grant_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_step_up_commits_on_grant_id ON public.client_step_up_commits USING btree (grant_id);


--
-- Name: index_client_step_up_context_transitions_on_from_state_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_step_up_context_transitions_on_from_state_id ON public.client_step_up_context_transitions USING btree (from_state_id);


--
-- Name: index_client_step_up_context_transitions_on_to_state_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_step_up_context_transitions_on_to_state_id ON public.client_step_up_context_transitions USING btree (to_state_id);


--
-- Name: index_client_step_up_contexts_on_grant_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_step_up_contexts_on_grant_id ON public.client_step_up_contexts USING btree (grant_id);


--
-- Name: index_client_step_up_contexts_on_state_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_step_up_contexts_on_state_id ON public.client_step_up_contexts USING btree (state_id);


--
-- Name: index_client_step_up_sessions_on_passkey_challenge_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_step_up_sessions_on_passkey_challenge_ref ON public.client_step_up_sessions USING btree (passkey_challenge_ref);


--
-- Name: index_client_step_up_sessions_on_user_token_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_step_up_sessions_on_user_token_id ON public.client_step_up_sessions USING btree (user_token_id);


--
-- Name: index_client_telephone_ceremony_transactions_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_telephone_ceremony_transactions_on_expires_at ON public.client_telephone_ceremony_transactions USING btree (expires_at);


--
-- Name: index_client_telephone_ceremony_transactions_on_grant_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_telephone_ceremony_transactions_on_grant_jti ON public.client_telephone_ceremony_transactions USING btree (grant_jti);


--
-- Name: index_client_telephone_ceremony_transactions_on_result_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_telephone_ceremony_transactions_on_result_jti ON public.client_telephone_ceremony_transactions USING btree (result_jti) WHERE (result_jti IS NOT NULL);


--
-- Name: index_client_telephone_ceremony_transactions_on_transaction_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_telephone_ceremony_transactions_on_transaction_id ON public.client_telephone_ceremony_transactions USING btree (transaction_id);


--
-- Name: index_client_tokens_on_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_created_at ON public.client_tokens USING btree (created_at);


--
-- Name: index_client_tokens_on_dbsc_session_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_tokens_on_dbsc_session_id ON public.client_tokens USING btree (dbsc_session_id);


--
-- Name: index_client_tokens_on_device_session_id_and_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_tokens_on_device_session_id_and_id ON public.client_tokens USING btree (device_session_id, id);


--
-- Name: index_client_tokens_on_discard_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_discard_at ON public.client_tokens USING btree (discard_at);


--
-- Name: index_client_tokens_on_established_authentication_method; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_established_authentication_method ON public.client_tokens USING btree (established_authentication_method);


--
-- Name: index_client_tokens_on_evidence_state_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_evidence_state_id ON public.client_tokens USING btree (evidence_state_id);


--
-- Name: index_client_tokens_on_oidc_connection_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_oidc_connection_id ON public.client_tokens USING btree (oidc_connection_id);


--
-- Name: index_client_tokens_on_oidc_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_oidc_jti ON public.client_tokens USING btree (oidc_jti);


--
-- Name: index_client_tokens_on_oidc_sid; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_oidc_sid ON public.client_tokens USING btree (oidc_sid);


--
-- Name: index_client_tokens_on_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_tokens_on_public_id ON public.client_tokens USING btree (public_id);


--
-- Name: index_client_tokens_on_purge_eligible_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_purge_eligible_at ON public.client_tokens USING btree (purge_eligible_at);


--
-- Name: index_client_tokens_on_refresh_token_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_tokens_on_refresh_token_digest ON public.client_tokens USING btree (refresh_token_digest);


--
-- Name: index_client_tokens_on_refresh_token_family_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_refresh_token_family_id ON public.client_tokens USING btree (refresh_token_family_id);


--
-- Name: index_client_tokens_on_rotated_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_rotated_at ON public.client_tokens USING btree (rotated_at);


--
-- Name: index_client_tokens_on_selected_account_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_selected_account_public_id ON public.client_tokens USING btree (selected_account_public_id);


--
-- Name: index_client_tokens_on_selected_avatar_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_selected_avatar_public_id ON public.client_tokens USING btree (selected_avatar_public_id);


--
-- Name: index_client_tokens_on_selected_collective_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_selected_collective_public_id ON public.client_tokens USING btree (selected_collective_public_id);


--
-- Name: index_client_tokens_on_subject_public_id_and_last_step_up_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_subject_public_id_and_last_step_up_at ON public.client_tokens USING btree (subject_public_id, last_step_up_at);


--
-- Name: index_client_tokens_on_subject_public_id_and_oidc_client_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_subject_public_id_and_oidc_client_id ON public.client_tokens USING btree (subject_public_id, oidc_client_id);


--
-- Name: index_client_tokens_on_subject_root_login_established_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_subject_root_login_established_at ON public.client_tokens USING btree (subject_public_id, root_login_established_at) WHERE (root_login_established_at IS NOT NULL);


--
-- Name: index_client_tokens_on_user_token_binding_method_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_user_token_binding_method_id ON public.client_tokens USING btree (user_token_binding_method_id);


--
-- Name: index_client_tokens_on_user_token_dbsc_status_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_user_token_dbsc_status_id ON public.client_tokens USING btree (user_token_dbsc_status_id);


--
-- Name: index_client_tokens_on_user_token_kind_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_user_token_kind_id ON public.client_tokens USING btree (user_token_kind_id);


--
-- Name: index_client_tokens_on_user_token_status_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_tokens_on_user_token_status_id ON public.client_tokens USING btree (user_token_status_id);


--
-- Name: index_client_totp_ceremony_transactions_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_totp_ceremony_transactions_on_expires_at ON public.client_totp_ceremony_transactions USING btree (expires_at);


--
-- Name: index_client_totp_ceremony_transactions_on_grant_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_totp_ceremony_transactions_on_grant_jti ON public.client_totp_ceremony_transactions USING btree (grant_jti);


--
-- Name: index_client_totp_ceremony_transactions_on_result_jti; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_totp_ceremony_transactions_on_result_jti ON public.client_totp_ceremony_transactions USING btree (result_jti) WHERE (result_jti IS NOT NULL);


--
-- Name: index_client_totp_ceremony_transactions_on_transaction_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_totp_ceremony_transactions_on_transaction_id ON public.client_totp_ceremony_transactions USING btree (transaction_id);


--
-- Name: index_client_verifications_on_token_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_verifications_on_token_digest ON public.client_verifications USING btree (token_digest);


--
-- Name: index_client_verifications_on_user_token_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_verifications_on_user_token_id ON public.client_verifications USING btree (user_token_id);


--
-- Name: index_identity_passkey_ceremony_candidates_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_identity_passkey_ceremony_candidates_on_expires_at ON public.identity_passkey_ceremony_candidates USING btree (expires_at);


--
-- Name: index_identity_passkey_ceremony_candidates_on_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_identity_passkey_ceremony_candidates_on_ref ON public.identity_passkey_ceremony_candidates USING btree (ref);


--
-- Name: index_identity_secret_credential_ceremony_candidates_on_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_identity_secret_credential_ceremony_candidates_on_ref ON public.identity_secret_credential_ceremony_candidates USING btree (ref);


--
-- Name: index_identity_social_ceremony_candidates_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_identity_social_ceremony_candidates_on_expires_at ON public.identity_social_ceremony_candidates USING btree (expires_at);


--
-- Name: index_identity_social_ceremony_candidates_on_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_identity_social_ceremony_candidates_on_ref ON public.identity_social_ceremony_candidates USING btree (ref);


--
-- Name: index_identity_totp_ceremony_candidates_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_identity_totp_ceremony_candidates_on_expires_at ON public.identity_totp_ceremony_candidates USING btree (expires_at);


--
-- Name: index_identity_totp_ceremony_candidates_on_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_identity_totp_ceremony_candidates_on_ref ON public.identity_totp_ceremony_candidates USING btree (ref);


--
-- Name: index_logout_transactions_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_logout_transactions_on_expires_at ON public.logout_transactions USING btree (expires_at);


--
-- Name: index_logout_transactions_on_issuer_and_audience_and_purpose; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_logout_transactions_on_issuer_and_audience_and_purpose ON public.logout_transactions USING btree (issuer, audience, purpose);


--
-- Name: index_logout_transactions_on_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_logout_transactions_on_public_id ON public.logout_transactions USING btree (public_id);


--
-- Name: index_logout_transactions_on_token_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_logout_transactions_on_token_digest ON public.logout_transactions USING btree (token_digest);


--
-- Name: index_op_app_authority_stop_epoch_cutoffs_on_stop_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_op_app_authority_stop_epoch_cutoffs_on_stop_id ON public.op_app_authority_stop_epoch_cutoffs USING btree (stop_id);


--
-- Name: index_op_app_authority_stop_grant_targets_on_grant_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_op_app_authority_stop_grant_targets_on_grant_id ON public.op_app_authority_stop_grant_targets USING btree (grant_id);


--
-- Name: index_op_app_authority_stop_participants_on_grant_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_op_app_authority_stop_participants_on_grant_id ON public.op_app_authority_stop_participants USING btree (grant_id);


--
-- Name: index_op_app_authority_stop_root_targets_on_root_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_op_app_authority_stop_root_targets_on_root_id ON public.op_app_authority_stop_root_targets USING btree (root_id);


--
-- Name: index_op_app_authority_stops_on_cause_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_op_app_authority_stops_on_cause_id ON public.op_app_authority_stops USING btree (cause_id);


--
-- Name: index_op_app_authority_stops_on_principal_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_op_app_authority_stops_on_principal_public_id ON public.op_app_authority_stops USING btree (principal_public_id);


--
-- Name: index_op_app_authority_stops_on_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_op_app_authority_stops_on_public_id ON public.op_app_authority_stops USING btree (public_id);


--
-- Name: index_op_app_authority_stops_on_realm_and_idempotency_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_op_app_authority_stops_on_realm_and_idempotency_digest ON public.op_app_authority_stops USING btree (realm, idempotency_digest);


--
-- Name: index_op_app_authority_stops_on_scope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_op_app_authority_stops_on_scope_id ON public.op_app_authority_stops USING btree (scope_id);


--
-- Name: index_op_app_grant_logout_hints_on_grant_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_op_app_grant_logout_hints_on_grant_id ON public.op_app_grant_logout_hints USING btree (grant_id);


--
-- Name: index_op_app_grants_on_client_token_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_op_app_grants_on_client_token_id ON public.op_app_grants USING btree (client_token_id);


--
-- Name: index_op_app_grants_on_oidc_client_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_op_app_grants_on_oidc_client_id ON public.op_app_grants USING btree (oidc_client_id);


--
-- Name: index_op_app_grants_on_public_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_op_app_grants_on_public_id ON public.op_app_grants USING btree (public_id);


--
-- Name: index_op_app_grants_on_refresh_token_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_op_app_grants_on_refresh_token_digest ON public.op_app_grants USING btree (refresh_token_digest) WHERE (refresh_token_digest IS NOT NULL);


--
-- Name: index_op_app_grants_on_revoked_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_op_app_grants_on_revoked_at ON public.op_app_grants USING btree (revoked_at);


--
-- Name: index_op_app_grants_on_subject_public_id_and_client_token_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_op_app_grants_on_subject_public_id_and_client_token_id ON public.op_app_grants USING btree (subject_public_id, client_token_id);


--
-- Name: index_security_consumed_jtis_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_security_consumed_jtis_on_expires_at ON public.security_consumed_jtis USING btree (expires_at);


--
-- Name: index_security_one_time_reveals_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_security_one_time_reveals_on_expires_at ON public.security_one_time_reveals USING btree (expires_at);


--
-- Name: index_security_one_time_reveals_on_jti_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_security_one_time_reveals_on_jti_digest ON public.security_one_time_reveals USING btree (jti_digest);


--
-- Name: index_turnstile_replays_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_turnstile_replays_on_expires_at ON public.turnstile_replays USING btree (expires_at);


--
-- Name: index_turnstile_replays_on_token_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_turnstile_replays_on_token_digest ON public.turnstile_replays USING btree (token_digest);


--
-- Name: uidx_client_oidc_resolution_pending; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uidx_client_oidc_resolution_pending ON public.client_oidc_session_resolutions USING btree (subject_public_id) WHERE ((status)::text = 'pending'::text);


--
-- Name: client_auth_ceremony_sessions client_auth_email_otp_proof_trigger; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER client_auth_email_otp_proof_trigger BEFORE UPDATE OF email_otp_context ON public.client_auth_ceremony_sessions FOR EACH ROW EXECUTE FUNCTION public.enforce_client_auth_email_otp_proof();


--
-- Name: client_email_ceremony_transactions client_email_terminal_otp_facts; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER client_email_terminal_otp_facts BEFORE UPDATE ON public.client_email_ceremony_transactions FOR EACH ROW EXECUTE FUNCTION public.enforce_client_email_terminal_otp_facts();


--
-- Name: client_telephone_ceremony_transactions client_telephone_terminal_otp_facts; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER client_telephone_terminal_otp_facts BEFORE UPDATE ON public.client_telephone_ceremony_transactions FOR EACH ROW EXECUTE FUNCTION public.enforce_client_telephone_terminal_otp_facts();


--
-- Name: client_email_ceremony_transactions client_email_otp_original_bootstrap_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_email_ceremony_transactions
    ADD CONSTRAINT client_email_otp_original_bootstrap_fk FOREIGN KEY (bootstrap_ceremony_transaction_ref) REFERENCES public.client_step_up_ceremony_transactions(transaction_id);


--
-- Name: op_app_authority_stops fk_app_stop_restrict_01; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stops
    ADD CONSTRAINT fk_app_stop_restrict_01 FOREIGN KEY (cause_id) REFERENCES public.op_app_authority_stop_causes(id) ON DELETE RESTRICT;


--
-- Name: op_app_authority_stops fk_app_stop_restrict_02; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stops
    ADD CONSTRAINT fk_app_stop_restrict_02 FOREIGN KEY (scope_id) REFERENCES public.op_app_authority_stop_scopes(id) ON DELETE RESTRICT;


--
-- Name: op_app_authority_stop_root_targets fk_app_stop_restrict_03; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_root_targets
    ADD CONSTRAINT fk_app_stop_restrict_03 FOREIGN KEY (stop_id) REFERENCES public.op_app_authority_stops(id) ON DELETE RESTRICT;


--
-- Name: op_app_authority_stop_root_targets fk_app_stop_restrict_04; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_root_targets
    ADD CONSTRAINT fk_app_stop_restrict_04 FOREIGN KEY (root_id) REFERENCES public.client_tokens(id) ON DELETE RESTRICT;


--
-- Name: op_app_authority_stop_grant_targets fk_app_stop_restrict_05; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_grant_targets
    ADD CONSTRAINT fk_app_stop_restrict_05 FOREIGN KEY (stop_id) REFERENCES public.op_app_authority_stops(id) ON DELETE RESTRICT;


--
-- Name: op_app_authority_stop_grant_targets fk_app_stop_restrict_06; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_grant_targets
    ADD CONSTRAINT fk_app_stop_restrict_06 FOREIGN KEY (grant_id) REFERENCES public.op_app_grants(id) ON DELETE RESTRICT;


--
-- Name: op_app_authority_stop_epoch_cutoffs fk_app_stop_restrict_07; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_epoch_cutoffs
    ADD CONSTRAINT fk_app_stop_restrict_07 FOREIGN KEY (stop_id) REFERENCES public.op_app_authority_stops(id) ON DELETE RESTRICT;


--
-- Name: op_app_authority_stop_participants fk_app_stop_restrict_08; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_participants
    ADD CONSTRAINT fk_app_stop_restrict_08 FOREIGN KEY (stop_id) REFERENCES public.op_app_authority_stops(id) ON DELETE RESTRICT;


--
-- Name: op_app_authority_stop_participants fk_app_stop_restrict_09; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_participants
    ADD CONSTRAINT fk_app_stop_restrict_09 FOREIGN KEY (grant_id) REFERENCES public.op_app_grants(id) ON DELETE RESTRICT;


--
-- Name: op_app_authority_stop_participants fk_app_stop_restrict_10; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_authority_stop_participants
    ADD CONSTRAINT fk_app_stop_restrict_10 FOREIGN KEY (status_id) REFERENCES public.op_app_authority_stop_participant_statuses(id) ON DELETE RESTRICT;


--
-- Name: client_auth_admission_bindings fk_client_admission_bindings_status; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_admission_bindings
    ADD CONSTRAINT fk_client_admission_bindings_status FOREIGN KEY (status_id) REFERENCES public.client_auth_admission_binding_statuses(id) ON DELETE RESTRICT;


--
-- Name: client_auth_admission_bindings fk_client_auth_admission_bindings_admitted_session; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_admission_bindings
    ADD CONSTRAINT fk_client_auth_admission_bindings_admitted_session FOREIGN KEY (admitted_auth_ceremony_session_id) REFERENCES public.client_auth_ceremony_sessions(id) ON DELETE RESTRICT;


--
-- Name: client_auth_bootstrap_tickets fk_client_auth_bootstrap_tickets_parent_transaction; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_bootstrap_tickets
    ADD CONSTRAINT fk_client_auth_bootstrap_tickets_parent_transaction FOREIGN KEY (parent_transaction_id) REFERENCES public.client_oidc_authorization_transactions(id) ON DELETE CASCADE;


--
-- Name: client_auth_ceremony_sessions fk_client_auth_ceremony_sessions_status; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_ceremony_sessions
    ADD CONSTRAINT fk_client_auth_ceremony_sessions_status FOREIGN KEY (status_id) REFERENCES public.client_auth_ceremony_session_statuses(id) ON DELETE RESTRICT;


--
-- Name: client_step_up_ceremony_transactions fk_client_ceremony_step_up_evidence_state; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_ceremony_transactions
    ADD CONSTRAINT fk_client_ceremony_step_up_evidence_state FOREIGN KEY (evidence_state_id) REFERENCES public.client_step_up_evidence_states(id) ON DELETE RESTRICT;


--
-- Name: client_device_sessions fk_client_device_sessions_on_current_refresh_token_owner; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_device_sessions
    ADD CONSTRAINT fk_client_device_sessions_on_current_refresh_token_owner FOREIGN KEY (id, current_refresh_token_id) REFERENCES public.client_tokens(device_session_id, id) ON DELETE SET NULL (current_refresh_token_id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: client_oidc_authorization_codes fk_client_oidc_authorization_code_transaction; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_authorization_codes
    ADD CONSTRAINT fk_client_oidc_authorization_code_transaction FOREIGN KEY (transaction_id) REFERENCES public.client_oidc_authorization_transactions(id) ON DELETE CASCADE;


--
-- Name: client_oidc_authorization_transactions fk_client_oidc_authorization_transactions_status; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_authorization_transactions
    ADD CONSTRAINT fk_client_oidc_authorization_transactions_status FOREIGN KEY (status_id) REFERENCES public.client_oidc_authorization_transaction_statuses(id) ON DELETE RESTRICT;


--
-- Name: client_oidc_par_contexts fk_client_oidc_par_context_transaction; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_par_contexts
    ADD CONSTRAINT fk_client_oidc_par_context_transaction FOREIGN KEY (transaction_id) REFERENCES public.client_oidc_authorization_transactions(id) ON DELETE CASCADE;


--
-- Name: client_oidc_par_receipts fk_client_oidc_par_receipt_context; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_par_receipts
    ADD CONSTRAINT fk_client_oidc_par_receipt_context FOREIGN KEY (transaction_id) REFERENCES public.client_oidc_par_contexts(transaction_id) ON DELETE CASCADE;


--
-- Name: client_tokens fk_client_token_step_up_evidence_state; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_tokens
    ADD CONSTRAINT fk_client_token_step_up_evidence_state FOREIGN KEY (evidence_state_id) REFERENCES public.client_step_up_evidence_states(id) ON DELETE RESTRICT;


--
-- Name: client_tokens fk_client_tokens_on_device_session_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_tokens
    ADD CONSTRAINT fk_client_tokens_on_device_session_id FOREIGN KEY (device_session_id) REFERENCES public.client_device_sessions(id) ON DELETE RESTRICT;


--
-- Name: client_tokens fk_client_tokens_on_oidc_connection_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_tokens
    ADD CONSTRAINT fk_client_tokens_on_oidc_connection_id FOREIGN KEY (oidc_connection_id) REFERENCES public.client_oidc_connections(id) ON DELETE SET NULL;


--
-- Name: client_tokens fk_client_tokens_on_subject_and_device_session; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_tokens
    ADD CONSTRAINT fk_client_tokens_on_subject_and_device_session FOREIGN KEY (subject_public_id, device_session_id) REFERENCES public.client_device_sessions(subject_public_id, id) ON DELETE RESTRICT;


--
-- Name: op_app_grants fk_op_app_grants_on_device_session_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_grants
    ADD CONSTRAINT fk_op_app_grants_on_device_session_id FOREIGN KEY (device_session_id) REFERENCES public.client_device_sessions(id) ON DELETE RESTRICT;


--
-- Name: base_sign_in_activations fk_rails_022ba3a03e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_activations
    ADD CONSTRAINT fk_rails_022ba3a03e FOREIGN KEY (root_session_id) REFERENCES public.client_tokens(id);


--
-- Name: base_sign_in_activation_credentials fk_rails_033cdbdc8e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_activation_credentials
    ADD CONSTRAINT fk_rails_033cdbdc8e FOREIGN KEY (activation_id) REFERENCES public.base_sign_in_activations(id);


--
-- Name: client_oidc_authorization_transactions fk_rails_033ead371e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_authorization_transactions
    ADD CONSTRAINT fk_rails_033ead371e FOREIGN KEY (secret_sign_in_flow_id) REFERENCES public.client_sign_in_flows(id) ON DELETE RESTRICT;


--
-- Name: base_sign_in_reservations fk_rails_0d442bd4b0; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_reservations
    ADD CONSTRAINT fk_rails_0d442bd4b0 FOREIGN KEY (authorization_transaction_id) REFERENCES public.client_oidc_authorization_transactions(id);


--
-- Name: client_verifications fk_rails_18a774c144; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_verifications
    ADD CONSTRAINT fk_rails_18a774c144 FOREIGN KEY (user_token_id) REFERENCES public.client_tokens(id) ON DELETE CASCADE;


--
-- Name: client_step_up_commits fk_rails_1e8492e340; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_commits
    ADD CONSTRAINT fk_rails_1e8492e340 FOREIGN KEY (root_token_id) REFERENCES public.client_tokens(id) ON DELETE CASCADE;


--
-- Name: client_totp_ceremony_transactions fk_rails_23f495015b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_totp_ceremony_transactions
    ADD CONSTRAINT fk_rails_23f495015b FOREIGN KEY (step_up_ceremony_transaction_ref) REFERENCES public.client_step_up_ceremony_transactions(transaction_id) ON DELETE RESTRICT;


--
-- Name: client_sensitive_admission_redemptions fk_rails_25af5e33b0; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_redemptions
    ADD CONSTRAINT fk_rails_25af5e33b0 FOREIGN KEY (sensitive_admission_id) REFERENCES public.client_sensitive_admissions(id);


--
-- Name: client_auth_ceremony_sessions fk_rails_268e296ad7; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_ceremony_sessions
    ADD CONSTRAINT fk_rails_268e296ad7 FOREIGN KEY (step_up_ceremony_transaction_ref) REFERENCES public.client_step_up_ceremony_transactions(transaction_id) ON DELETE RESTRICT;


--
-- Name: client_sign_in_flows fk_rails_270e4e1241; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_in_flows
    ADD CONSTRAINT fk_rails_270e4e1241 FOREIGN KEY (state_id) REFERENCES public.client_sign_in_flow_states(id) ON DELETE RESTRICT;


--
--
-- Name: base_sign_in_cookie_deliveries fk_rails_2912622349; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_cookie_deliveries
    ADD CONSTRAINT fk_rails_2912622349 FOREIGN KEY (activation_id) REFERENCES public.base_sign_in_activations(id);


--
-- Name: client_secret_sign_in_receipts fk_rails_33b6c86074; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_secret_sign_in_receipts
    ADD CONSTRAINT fk_rails_33b6c86074 FOREIGN KEY (sign_in_flow_id) REFERENCES public.client_sign_in_flows(id);


--
-- Name: identity_passkey_ceremony_candidates fk_rails_361c3e050e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.identity_passkey_ceremony_candidates
    ADD CONSTRAINT fk_rails_361c3e050e FOREIGN KEY (step_up_ceremony_transaction_ref) REFERENCES public.client_step_up_ceremony_transactions(transaction_id) ON DELETE RESTRICT;


--
-- Name: client_sensitive_admission_audit_outboxes fk_rails_3831150218; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_audit_outboxes
    ADD CONSTRAINT fk_rails_3831150218 FOREIGN KEY (delivery_state_id) REFERENCES public.client_step_up_audit_outbox_delivery_states(id);


--
-- Name: client_auth_admission_bindings fk_rails_39848a51b7; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_admission_bindings
    ADD CONSTRAINT fk_rails_39848a51b7 FOREIGN KEY (auth_ceremony_session_id) REFERENCES public.client_auth_ceremony_sessions(id) ON DELETE RESTRICT;


--
-- Name: client_visa_sensitive_admissions fk_rails_41eeb7bc71; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_visa_sensitive_admissions
    ADD CONSTRAINT fk_rails_41eeb7bc71 FOREIGN KEY (auth_admission_binding_id) REFERENCES public.client_auth_admission_bindings(id) ON DELETE RESTRICT;


--
-- Name: client_session_limit_resolution_transactions fk_rails_43ba40ab14; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_session_limit_resolution_transactions
    ADD CONSTRAINT fk_rails_43ba40ab14 FOREIGN KEY (oidc_authorization_transaction_id) REFERENCES public.client_oidc_authorization_transactions(id) ON DELETE RESTRICT;


--
-- Name: client_step_up_audit_outboxes fk_rails_4cc3a68107; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_audit_outboxes
    ADD CONSTRAINT fk_rails_4cc3a68107 FOREIGN KEY (delivery_state_id) REFERENCES public.client_step_up_audit_outbox_delivery_states(id);


--
-- Name: client_sign_up_flows fk_rails_533362926d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_up_flows
    ADD CONSTRAINT fk_rails_533362926d FOREIGN KEY (status_id) REFERENCES public.client_sign_up_flow_statuses(id) ON DELETE RESTRICT;


--
-- Name: client_oidc_step_up_bindings fk_rails_54ac107c64; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_step_up_bindings
    ADD CONSTRAINT fk_rails_54ac107c64 FOREIGN KEY (step_up_ceremony_transaction_id) REFERENCES public.client_step_up_ceremony_transactions(id) ON DELETE CASCADE NOT VALID;


--
-- Name: client_step_up_context_transitions fk_rails_5bff08accd; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_context_transitions
    ADD CONSTRAINT fk_rails_5bff08accd FOREIGN KEY (owner_id) REFERENCES public.client_step_up_contexts(id) ON DELETE CASCADE;


--
-- Name: client_step_up_context_transitions fk_rails_5c9cc84b15; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_context_transitions
    ADD CONSTRAINT fk_rails_5c9cc84b15 FOREIGN KEY (from_state_id) REFERENCES public.client_step_up_context_states(id);


--
-- Name: identity_totp_ceremony_candidates fk_rails_5e9f08645d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.identity_totp_ceremony_candidates
    ADD CONSTRAINT fk_rails_5e9f08645d FOREIGN KEY (step_up_ceremony_transaction_ref) REFERENCES public.client_step_up_ceremony_transactions(transaction_id) ON DELETE RESTRICT;


--
-- Name: op_app_step_up_refresh_credentials fk_rails_5ee03117e7; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_step_up_refresh_credentials
    ADD CONSTRAINT fk_rails_5ee03117e7 FOREIGN KEY (grant_id) REFERENCES public.op_app_grants(id) ON DELETE CASCADE;


--
-- Name: client_step_up_sessions fk_rails_64ec203fd3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_sessions
    ADD CONSTRAINT fk_rails_64ec203fd3 FOREIGN KEY (user_token_id) REFERENCES public.client_tokens(id) ON DELETE CASCADE;


--
-- Name: base_sign_in_cookie_delivery_consumptions fk_rails_6e5bd049c9; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_cookie_delivery_consumptions
    ADD CONSTRAINT fk_rails_6e5bd049c9 FOREIGN KEY (delivery_id) REFERENCES public.base_sign_in_cookie_deliveries(id);


--
-- Name: client_oidc_step_up_requests fk_rails_6ecaf90058; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_step_up_requests
    ADD CONSTRAINT fk_rails_6ecaf90058 FOREIGN KEY (reference_digest) REFERENCES public.client_oidc_pushed_requests(reference_digest) ON DELETE CASCADE NOT VALID;


--
-- Name: client_token_dbsc_credentials fk_rails_7465846ff8; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_token_dbsc_credentials
    ADD CONSTRAINT fk_rails_7465846ff8 FOREIGN KEY (token_id) REFERENCES public.client_tokens(id) ON DELETE CASCADE;



--
-- Name: client_auth_admission_bindings fk_rails_75a744b56d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_admission_bindings
    ADD CONSTRAINT fk_rails_75a744b56d FOREIGN KEY (step_up_ceremony_transaction_id) REFERENCES public.client_step_up_ceremony_transactions(id) ON DELETE RESTRICT;


--
-- Name: client_step_up_contexts fk_rails_7698ba46ba; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_contexts
    ADD CONSTRAINT fk_rails_7698ba46ba FOREIGN KEY (grant_id) REFERENCES public.op_app_grants(id);


--
-- Name: client_sign_up_flows fk_rails_7b193122e7; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_up_flows
    ADD CONSTRAINT fk_rails_7b193122e7 FOREIGN KEY (token_id) REFERENCES public.client_tokens(id) ON DELETE RESTRICT;


--
-- Name: client_oidc_session_resolutions fk_rails_7b4b83a4ef; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_session_resolutions
    ADD CONSTRAINT fk_rails_7b4b83a4ef FOREIGN KEY (admission_binding_id) REFERENCES public.client_auth_admission_bindings(id) ON DELETE CASCADE;


--
-- Name: client_token_dbsc_challenges fk_rails_7ed14683a0; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_token_dbsc_challenges
    ADD CONSTRAINT fk_rails_7ed14683a0 FOREIGN KEY (token_id) REFERENCES public.client_tokens(id) ON DELETE CASCADE;


--
-- Name: client_step_up_contexts fk_rails_7fbe0191be; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_contexts
    ADD CONSTRAINT fk_rails_7fbe0191be FOREIGN KEY (state_id) REFERENCES public.client_step_up_context_states(id);


--
-- Name: client_step_up_commits fk_rails_805a0ebac7; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_commits
    ADD CONSTRAINT fk_rails_805a0ebac7 FOREIGN KEY (grant_id) REFERENCES public.op_app_grants(id);


--
-- Name: client_oidc_step_up_bindings fk_rails_8171fe05bd; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_step_up_bindings
    ADD CONSTRAINT fk_rails_8171fe05bd FOREIGN KEY (authorization_transaction_id) REFERENCES public.client_oidc_authorization_transactions(id) ON DELETE CASCADE NOT VALID;


--
-- Name: client_visa_social_link_admissions fk_rails_8254883071; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_visa_social_link_admissions
    ADD CONSTRAINT fk_rails_8254883071 FOREIGN KEY (step_up_ceremony_transaction_id) REFERENCES public.client_step_up_ceremony_transactions(id) ON DELETE RESTRICT;


--
-- Name: client_sensitive_admission_attachments fk_rails_8b274e255f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_attachments
    ADD CONSTRAINT fk_rails_8b274e255f FOREIGN KEY (sensitive_admission_id) REFERENCES public.client_sensitive_admissions(id);


--
-- Name: client_step_up_sessions fk_rails_96e42d5326; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_sessions
    ADD CONSTRAINT fk_rails_96e42d5326 FOREIGN KEY (step_up_ceremony_transaction_ref) REFERENCES public.client_step_up_ceremony_transactions(transaction_id) ON DELETE RESTRICT;


--
-- Name: client_sign_up_flows fk_rails_9b095e8b9b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_up_flows
    ADD CONSTRAINT fk_rails_9b095e8b9b FOREIGN KEY (auth_admission_binding_id) REFERENCES public.client_auth_admission_bindings(id) ON DELETE RESTRICT;


--
-- Name: client_sign_up_flows fk_rails_9b0b63a0c6; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_up_flows
    ADD CONSTRAINT fk_rails_9b0b63a0c6 FOREIGN KEY (cleanup_status_id) REFERENCES public.client_sign_up_flow_cleanup_statuses(id);


--
-- Name: client_session_limit_resolution_transactions fk_rails_9b828d9261; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_session_limit_resolution_transactions
    ADD CONSTRAINT fk_rails_9b828d9261 FOREIGN KEY (state_id) REFERENCES public.client_session_limit_resolution_states(id) ON DELETE RESTRICT;


--
-- Name: client_oidc_sign_toggle_references fk_rails_9f741e1046; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_sign_toggle_references
    ADD CONSTRAINT fk_rails_9f741e1046 FOREIGN KEY (authorization_transaction_id) REFERENCES public.client_oidc_authorization_transactions(id) ON DELETE CASCADE;


--
-- Name: client_session_limit_resolution_transactions fk_rails_a143c4909c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_session_limit_resolution_transactions
    ADD CONSTRAINT fk_rails_a143c4909c FOREIGN KEY (sign_in_flow_id) REFERENCES public.client_sign_in_flows(id) ON DELETE RESTRICT;


--
-- Name: client_oidc_step_up_bindings fk_rails_a1b506a753; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_step_up_bindings
    ADD CONSTRAINT fk_rails_a1b506a753 FOREIGN KEY (grant_id) REFERENCES public.op_app_grants(id) ON DELETE CASCADE NOT VALID;


--
-- Name: client_step_up_context_transitions fk_rails_a8501b1782; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_context_transitions
    ADD CONSTRAINT fk_rails_a8501b1782 FOREIGN KEY (to_state_id) REFERENCES public.client_step_up_context_states(id);


--
-- Name: client_passkey_ceremony_transactions fk_rails_aac854f11a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_passkey_ceremony_transactions
    ADD CONSTRAINT fk_rails_aac854f11a FOREIGN KEY (step_up_ceremony_transaction_ref) REFERENCES public.client_step_up_ceremony_transactions(transaction_id) ON DELETE RESTRICT;


--
-- Name: client_step_up_audit_outbox_attempts fk_rails_b57fda7e48; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_audit_outbox_attempts
    ADD CONSTRAINT fk_rails_b57fda7e48 FOREIGN KEY (outbox_id) REFERENCES public.client_step_up_audit_outboxes(id) ON DELETE CASCADE;


--
-- Name: base_sign_in_activations fk_rails_ba110256cb; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_activations
    ADD CONSTRAINT fk_rails_ba110256cb FOREIGN KEY (reservation_id) REFERENCES public.base_sign_in_reservations(id);


--
-- Name: client_sign_in_flows fk_rails_bd772deef1; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sign_in_flows
    ADD CONSTRAINT fk_rails_bd772deef1 FOREIGN KEY (token_id) REFERENCES public.client_tokens(id) ON DELETE CASCADE;


--
-- Name: base_sign_in_prior_revocations fk_rails_bf285c9e14; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.base_sign_in_prior_revocations
    ADD CONSTRAINT fk_rails_bf285c9e14 FOREIGN KEY (reservation_id) REFERENCES public.base_sign_in_reservations(id);


--
-- Name: client_sensitive_admission_audit_attempts fk_rails_bf73f087c8; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_audit_attempts
    ADD CONSTRAINT fk_rails_bf73f087c8 FOREIGN KEY (outbox_id) REFERENCES public.client_sensitive_admission_audit_outboxes(id);


--
-- Name: client_tokens fk_rails_c11b41180d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_tokens
    ADD CONSTRAINT fk_rails_c11b41180d FOREIGN KEY (user_token_status_id) REFERENCES public.client_token_statuses(id) ON DELETE RESTRICT;


--
-- Name: client_visa_social_link_admissions fk_rails_c1ae9d5a21; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_visa_social_link_admissions
    ADD CONSTRAINT fk_rails_c1ae9d5a21 FOREIGN KEY (oidc_authorization_transaction_id) REFERENCES public.client_oidc_authorization_transactions(id) ON DELETE RESTRICT;


--
-- Name: client_step_up_contexts fk_rails_c49f7b9b41; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_step_up_contexts
    ADD CONSTRAINT fk_rails_c49f7b9b41 FOREIGN KEY (oidc_authorization_transaction_id) REFERENCES public.client_oidc_authorization_transactions(id) ON DELETE CASCADE;


--
-- Name: client_auth_admission_bindings fk_rails_cb75eed72c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_admission_bindings
    ADD CONSTRAINT fk_rails_cb75eed72c FOREIGN KEY (base_token_id) REFERENCES public.client_tokens(id) ON DELETE RESTRICT;


--
-- Name: op_app_grant_logout_hints fk_rails_cdfc332d97; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.op_app_grant_logout_hints
    ADD CONSTRAINT fk_rails_cdfc332d97 FOREIGN KEY (grant_id) REFERENCES public.op_app_grants(id) ON DELETE CASCADE;


--
-- Name: client_visa_sensitive_admissions fk_rails_cfa9d57c6a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_visa_sensitive_admissions
    ADD CONSTRAINT fk_rails_cfa9d57c6a FOREIGN KEY (oidc_authorization_transaction_id) REFERENCES public.client_oidc_authorization_transactions(id) ON DELETE RESTRICT;


--
-- Name: client_sensitive_admission_sessions fk_rails_d16a7bb21e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_sessions
    ADD CONSTRAINT fk_rails_d16a7bb21e FOREIGN KEY (sensitive_admission_id) REFERENCES public.client_sensitive_admissions(id);


--
-- Name: client_visa_sensitive_admissions fk_rails_d36b9e0130; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_visa_sensitive_admissions
    ADD CONSTRAINT fk_rails_d36b9e0130 FOREIGN KEY (step_up_ceremony_transaction_id) REFERENCES public.client_step_up_ceremony_transactions(id) ON DELETE RESTRICT;


--
-- Name: client_visa_social_link_admissions fk_rails_d750dc1bec; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_visa_social_link_admissions
    ADD CONSTRAINT fk_rails_d750dc1bec FOREIGN KEY (social_ceremony_transaction_id) REFERENCES public.client_social_ceremony_transactions(id) ON DELETE RESTRICT;


--
-- Name: client_sensitive_admission_confirmations fk_rails_d94a8fdc12; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_sensitive_admission_confirmations
    ADD CONSTRAINT fk_rails_d94a8fdc12 FOREIGN KEY (sensitive_admission_id) REFERENCES public.client_sensitive_admissions(id);


--
-- Name: client_emergency_sign_in_operations fk_rails_e979437e5d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_emergency_sign_in_operations
    ADD CONSTRAINT fk_rails_e979437e5d FOREIGN KEY (client_token_id) REFERENCES public.client_tokens(id);


--
-- Name: client_auth_admission_bindings fk_rails_eafe7e9042; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_auth_admission_bindings
    ADD CONSTRAINT fk_rails_eafe7e9042 FOREIGN KEY (authorization_transaction_id) REFERENCES public.client_oidc_authorization_transactions(id) ON DELETE RESTRICT;


--
-- Name: client_visa_social_link_admissions fk_rails_f1f2ab57eb; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_visa_social_link_admissions
    ADD CONSTRAINT fk_rails_f1f2ab57eb FOREIGN KEY (auth_admission_binding_id) REFERENCES public.client_auth_admission_bindings(id) ON DELETE RESTRICT;


--
-- Name: client_tokens fk_rails_f69bf5b8f0; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_tokens
    ADD CONSTRAINT fk_rails_f69bf5b8f0 FOREIGN KEY (user_token_kind_id) REFERENCES public.client_token_kinds(id) ON DELETE RESTRICT;


--
-- Name: client_oidc_session_resolutions fk_rails_fbae96283c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_session_resolutions
    ADD CONSTRAINT fk_rails_fbae96283c FOREIGN KEY (transaction_id) REFERENCES public.client_oidc_authorization_transactions(id) ON DELETE CASCADE;


--
-- Name: client_oidc_authorization_pkce_challenges fk_rails_fd5f0fd547; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_authorization_pkce_challenges
    ADD CONSTRAINT fk_rails_fd5f0fd547 FOREIGN KEY (oidc_authorization_transaction_id) REFERENCES public.client_oidc_authorization_transactions(id) ON DELETE CASCADE;


--
-- Name: client_tokens fk_user_tokens_on_user_token_binding_method_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_tokens
    ADD CONSTRAINT fk_user_tokens_on_user_token_binding_method_id FOREIGN KEY (user_token_binding_method_id) REFERENCES public.client_token_binding_methods(id);


--
-- Name: client_tokens fk_user_tokens_on_user_token_dbsc_status_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_tokens
    ADD CONSTRAINT fk_user_tokens_on_user_token_dbsc_status_id FOREIGN KEY (user_token_dbsc_status_id) REFERENCES public.client_token_dbsc_statuses(id);


--
-- Name: client_oidc_grant_issuances; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_grant_issuances (
    authorization_transaction_id bigint CONSTRAINT client_oidc_grant_issuances_authorization_transaction__not_null NOT NULL,
    grant_id bigint NOT NULL
);


--
-- Name: client_oidc_grant_issuances_authorization_transaction_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_oidc_grant_issuances_authorization_transaction_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_oidc_grant_issuances_authorization_transaction_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_oidc_grant_issuances_authorization_transaction_id_seq OWNED BY public.client_oidc_grant_issuances.authorization_transaction_id;


--
-- Name: client_oidc_grant_issuances authorization_transaction_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_grant_issuances ALTER COLUMN authorization_transaction_id SET DEFAULT nextval('public.client_oidc_grant_issuances_authorization_transaction_id_seq'::regclass);


--
-- Name: client_oidc_grant_issuances client_oidc_grant_issuances_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_grant_issuances
    ADD CONSTRAINT client_oidc_grant_issuances_pkey PRIMARY KEY (authorization_transaction_id);


--
-- Name: index_client_oidc_grant_issuances_on_grant_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_oidc_grant_issuances_on_grant_id ON public.client_oidc_grant_issuances USING btree (grant_id);


--
-- Name: client_oidc_grant_issuances fk_rails_27d9470a11; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_grant_issuances
    ADD CONSTRAINT fk_rails_27d9470a11 FOREIGN KEY (grant_id) REFERENCES public.op_app_grants(id) ON DELETE CASCADE;


--
-- Name: client_oidc_grant_issuances fk_rails_73cf5ba7b7; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_grant_issuances
    ADD CONSTRAINT fk_rails_73cf5ba7b7 FOREIGN KEY (authorization_transaction_id) REFERENCES public.client_oidc_authorization_transactions(id) ON DELETE CASCADE;


--
-- PostgreSQL database dump complete
--

SET search_path TO "$user", public;

--
-- Name: client_oidc_logout_operations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_oidc_logout_operations (
    id bigint NOT NULL,
    operation_digest character varying(64) NOT NULL,
    root_public_id character varying(21) NOT NULL,
    outcome character varying(9) NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    CONSTRAINT chk_client_oidc_logout_outcome CHECK (((outcome)::text = ANY ((ARRAY['pending'::character varying, 'cancelled'::character varying, 'stopped'::character varying])::text[])))
);
ALTER TABLE ONLY public.client_oidc_logout_operations ALTER COLUMN id SET (pg_attver=5641301624);
ALTER TABLE ONLY public.client_oidc_logout_operations ALTER COLUMN operation_digest SET (pg_attver=5641301624);
ALTER TABLE ONLY public.client_oidc_logout_operations ALTER COLUMN root_public_id SET (pg_attver=5641301624);
ALTER TABLE ONLY public.client_oidc_logout_operations ALTER COLUMN outcome SET (pg_attver=5641301624);
ALTER TABLE ONLY public.client_oidc_logout_operations ALTER COLUMN expires_at SET (pg_attver=5641301624);


--
-- Name: client_oidc_logout_operations_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_oidc_logout_operations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_oidc_logout_operations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_oidc_logout_operations_id_seq OWNED BY public.client_oidc_logout_operations.id;


--
-- Name: client_oidc_logout_operations id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_logout_operations ALTER COLUMN id SET DEFAULT nextval('public.client_oidc_logout_operations_id_seq'::regclass);


--
-- Name: client_oidc_logout_operations client_oidc_logout_operations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_oidc_logout_operations
    ADD CONSTRAINT client_oidc_logout_operations_pkey PRIMARY KEY (id);


--
-- Name: index_client_oidc_logout_operations_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_oidc_logout_operations_on_expires_at ON public.client_oidc_logout_operations USING btree (expires_at);


--
-- Name: index_client_oidc_logout_operations_on_operation_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_oidc_logout_operations_on_operation_digest ON public.client_oidc_logout_operations USING btree (operation_digest);


--
-- Name: client_settings_passkey_candidates; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_settings_passkey_candidates (
    id bigint NOT NULL,
    enrollment_id bigint NOT NULL,
    payload text NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.client_settings_passkey_candidates ALTER COLUMN id SET (pg_attver=39533166392);
ALTER TABLE ONLY public.client_settings_passkey_candidates ALTER COLUMN enrollment_id SET (pg_attver=39533166392);
ALTER TABLE ONLY public.client_settings_passkey_candidates ALTER COLUMN payload SET (pg_attver=39533166392);
ALTER TABLE ONLY public.client_settings_passkey_candidates ALTER COLUMN created_at SET (pg_attver=39533166392);
ALTER TABLE ONLY public.client_settings_passkey_candidates ALTER COLUMN updated_at SET (pg_attver=39533166392);


--
-- Name: client_settings_passkey_candidates_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_settings_passkey_candidates_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_settings_passkey_candidates_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_settings_passkey_candidates_id_seq OWNED BY public.client_settings_passkey_candidates.id;


--
-- Name: client_settings_passkey_enrollments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_settings_passkey_enrollments (
    id bigint NOT NULL,
    browser_digest character varying(64) NOT NULL,
    payload text NOT NULL,
    expires_at timestamp(6) with time zone NOT NULL,
    created_at timestamp(6) with time zone NOT NULL,
    updated_at timestamp(6) with time zone NOT NULL
);
ALTER TABLE ONLY public.client_settings_passkey_enrollments ALTER COLUMN id SET (pg_attver=39533121168);
ALTER TABLE ONLY public.client_settings_passkey_enrollments ALTER COLUMN browser_digest SET (pg_attver=39533121168);
ALTER TABLE ONLY public.client_settings_passkey_enrollments ALTER COLUMN payload SET (pg_attver=39533121168);
ALTER TABLE ONLY public.client_settings_passkey_enrollments ALTER COLUMN expires_at SET (pg_attver=39533121168);
ALTER TABLE ONLY public.client_settings_passkey_enrollments ALTER COLUMN created_at SET (pg_attver=39533121168);
ALTER TABLE ONLY public.client_settings_passkey_enrollments ALTER COLUMN updated_at SET (pg_attver=39533121168);


--
-- Name: client_settings_passkey_enrollments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_settings_passkey_enrollments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_settings_passkey_enrollments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_settings_passkey_enrollments_id_seq OWNED BY public.client_settings_passkey_enrollments.id;


--
-- Name: client_settings_passkey_candidates id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_settings_passkey_candidates ALTER COLUMN id SET DEFAULT nextval('public.client_settings_passkey_candidates_id_seq'::regclass);


--
-- Name: client_settings_passkey_enrollments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_settings_passkey_enrollments ALTER COLUMN id SET DEFAULT nextval('public.client_settings_passkey_enrollments_id_seq'::regclass);


--
-- Name: client_settings_passkey_candidates client_settings_passkey_candidates_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_settings_passkey_candidates
    ADD CONSTRAINT client_settings_passkey_candidates_pkey PRIMARY KEY (id);


--
-- Name: client_settings_passkey_enrollments client_settings_passkey_enrollments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_settings_passkey_enrollments
    ADD CONSTRAINT client_settings_passkey_enrollments_pkey PRIMARY KEY (id);


--
-- Name: index_client_settings_passkey_candidates_on_enrollment_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_settings_passkey_candidates_on_enrollment_id ON public.client_settings_passkey_candidates USING btree (enrollment_id);


--
-- Name: index_client_settings_passkey_enrollments_on_browser_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_client_settings_passkey_enrollments_on_browser_digest ON public.client_settings_passkey_enrollments USING btree (browser_digest);


--
-- Name: index_client_settings_passkey_enrollments_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_client_settings_passkey_enrollments_on_expires_at ON public.client_settings_passkey_enrollments USING btree (expires_at);


--
-- Name: client_settings_passkey_candidates fk_rails_3fcc32528b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_settings_passkey_candidates
    ADD CONSTRAINT fk_rails_3fcc32528b FOREIGN KEY (enrollment_id) REFERENCES public.client_settings_passkey_enrollments(id) ON DELETE CASCADE;


ALTER TABLE ONLY public.client_sign_in_flows
    ADD CONSTRAINT fk_client_sign_in_flow_auth_admission FOREIGN KEY (auth_admission_binding_id) REFERENCES public.client_auth_admission_bindings(id);


INSERT INTO "schema_migrations" (version) VALUES
('20261130011402'),
('20261130011401'),
('20261130011400'),
('20261130011300'),
('20261130011200'),
('20261129100501'),
('20261129100500'),
('20261124120000'),
('20261123161100'),
('20261123161000'),
('20261122122000'),
('20261122121000'),
('20261122120000'),
('20261121225000'),
('20261121120003'),
('20261121120002'),
('20261121120001'),
('20261121120000'),
('20261120160300'),
('20261120160000'),
('20261118211711'),
('20261118211636'),
('20261118183100'),
('20261118183000'),
('20261118170001'),
('20261118170000'),
('20261117232135'),
('20261117225123'),
('20261117224230'),
('20261117223634'),
('20261114171649'),
('20261114171124'),
('20261114170950'),
('20261114170946'),
('20261114170941'),
('20261114010255'),
('20261112130236'),
('20261112130229'),
('20261112125744'),
('20261112125742'),
('20261112125731'),
('20261112114636'),
('20261112113551'),
('20261112113549'),
('20261112113547'),
('20261112113544'),
('20261112113542'),
('20261112113539'),
('20261112113537'),
('20261112111814'),
('20261112111732'),
('20261112111102'),
('20261112111049'),
('20261112110203'),
('20261105050418'),
('20261105050417'),
('20261105050239'),
('20261105050223'),
('20261105044804'),
('20261105035150'),
('20261104102812'),
('20261104102755'),
('20261104101950'),
('20261104101933'),
('20261104101408'),
('20261104101051'),
('20261103183201'),
('20261103183200'),
('20261103112925'),
('20261103112921'),
('20261101073139'),
('20261101073138'),
('20261101073137'),
('20261101041004'),
('20261101041003'),
('20261101041002'),
('20261101041001'),
('20261101041000'),
('20261101034340'),
('20261101034339'),
('20261101034338'),
('20261101034333'),
('20261101034328'),
('20261101031900'),
('20261101031816'),
('20261101031805'),
('20261101031715'),
('20261101031705'),
('20261026190823'),
('20261026185751'),
('20261025120400'),
('20261025120301'),
('20261025120300'),
('20261025120200'),
('20261025120100'),
('20261025120000'),
('20261025100100'),
('20261024143000'),
('20261023194738'),
('20261023194737'),
('20261023191141'),
('20261023190906'),
('20261023130003'),
('20261023130002'),
('20261023130001'),
('20261023130000'),
('20261023120003'),
('20261023120000'),
('20261020130001'),
('20261020130000'),
('20261020120001'),
('20261020120000'),
('20261020110001'),
('20261020110000'),
('20261019110917'),
('20261019110913'),
('20261019110909'),
('20261019110905'),
('20261019035651'),
('20261019035536'),
('20261019032904'),
('20261017150000'),
('20261017140000'),
('20261017070000'),
('20261016210020'),
('20261016210013'),
('20261016210010'),
('20261016200000'),
('20261016160070'),
('20261016160060'),
('20261016160050'),
('20261016160040'),
('20261016160030'),
('20261016160020'),
('20261016160010'),
('20261016160000'),
('20261014120000'),
('20261012093101'),
('20261012093001'),
('20261012092103'),
('20261012092003'),
('20261008150716'),
('20261008145850'),
('20261008094435'),
('20261008093810'),
('20261008062953'),
('20261008062818'),
('20261007223842'),
('20261007223739'),
('20261007161124'),
('20261007160107'),
('20261007153150'),
('20261006230003'),
('20261006230002'),
('20261006230001'),
('20261006230000'),
('20261006220000'),
('20261006210010'),
('20261006210000'),
('20261006200000'),
('20261006195000'),
('20261006190100'),
('20261006190000'),
('20261006170000'),
('20261006160000'),
('20261006150000'),
('20261006140000'),
('20261006130000'),
('20261006120000'),
('20261006110003'),
('20261005080938'),
('20261005080855'),
('20261005045901'),
('20261003221628'),
('20261003215633'),
('20261003215004'),
('20261003202100'),
('20261003185506'),
('20261003183659'),
('20261003181712'),
('20261003175614'),
('20261002120000'),
('20260926170000'),
('20260924156000'),
('20260924155000'),
('20260924154000'),
('20260924153000'),
('20260924152000'),
('20260924151000'),
('20260924150000'),
('20260922120100'),
('20260922120000'),
('20260921140100'),
('20260921140000'),
('20260921133000'),
('20260920152001'),
('20260920152000'),
('20260920151000'),
('20260920150000'),
('20260917130000'),
('20260915180000'),
('20260915170000'),
('20260915160000'),
('20260913150000'),
('20260913140000'),
('20260905000000'),
('20260831064124'),
('20260831064102'),
('20260727100001'),
('20260727100000'),
('20260710220000'),
('20260626000000'),
('20260624000000'),
('20260623120000'),
('20260621150000'),
('20260619120000'),
('20260618130000'),
('20260618120000'),
('20260616150020'),
('20260616150010'),
('20260616150005'),
('20260616150000'),
('20260612000001'),
('20260611150000'),
('20260611100000'),
('20260606120000'),
('20260603140000'),
('20260603130000'),
('20260603124000'),
('20260603123000'),
('20260603122000'),
('20260603121000'),
('20260603120000'),
('20260530130100'),
('20260530130000'),
('20260528183000'),
('20260528162100'),
('20260526120100'),
('20260526120000'),
('20260525233000'),
('20260525210000'),
('20260525200500'),
('20260525200000'),
('20260525131500'),
('20260525124500'),
('20260525123000'),
('20260520190000'),
('20260520143011'),
('20260520143002'),
('20260520130000'),
('20260519111000'),
('20260519110000'),
('20260519092000'),
('20260519091000'),
('20260519090000'),
('20260518085548'),
('20260518084934'),
('20260518044313'),
('20260518020000'),
('20260517120000'),
('20260508202600'),
('20260508160000'),
('20260508151000'),
('20260508140999'),
('20260508135006'),
('20260507010001'),
('20260501000000');

