export interface MusicPlayerAppElement extends HTMLElement {
  navigate(page: string): void;
  handleNavigationEndpoint(endpoint: object): void;
  networkManager: {
    fetch: <ReturnType, Data>(url: string, data: Data) => Promise<ReturnType>;
  };
}
