ALTER TABLE document_links ADD COLUMN allows_review boolean NOT NULL DEFAULT false;

CREATE TABLE customer_document_reviews (
    inspection_id text PRIMARY KEY REFERENCES documents,
    decision text NOT NULL CHECK (decision IN ('accepted', 'remarks')),
    remarks text NOT NULL DEFAULT '',
    responded_at timestamptz NOT NULL DEFAULT now(),
    CHECK ((decision = 'remarks') = (length(remarks) > 0))
);

CREATE INDEX document_links_review_inspection ON document_links(inspection_id)
    WHERE allows_review AND revoked_at IS NULL;
