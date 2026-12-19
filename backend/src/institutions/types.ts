export interface Institution {
  id: string;
  name: string;
  shortName: string;
  slug: string;
  websiteUrl: string;
  isActive: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface InstitutionFields {
  name?: string;
  shortName?: string;
  slug?: string;
  websiteUrl?: string;
}

export interface InstitutionList {
  items: Institution[];
  total: number;
  page: number;
  pageSize: number;
}

export interface InstitutionStore {
  list(input: {
    search: string;
    page: number;
    pageSize: number;
    activeOnly?: boolean;
  }): Promise<InstitutionList>;
  get(id: string): Promise<Institution | null>;
  create(fields: Required<InstitutionFields>): Promise<Institution>;
  update(id: string, fields: InstitutionFields): Promise<Institution | null>;
  setActive(id: string, isActive: boolean): Promise<Institution | null>;
}
