import { LightningElement, api, track } from 'lwc';
import getRelatedRecords from '@salesforce/apex/RelatedRecordsController.getRelatedRecords';

const PAGE_SIZE = 50;

const COLUMNS = [
    {
        label: 'Type',
        fieldName: 'recordType',
        type: 'text'
    },
    {
        label: 'Name',
        fieldName: 'recordName',
        type: 'text',
        sortable: true
    },
    {
        label: 'Related record',
        fieldName: 'parentName',
        type: 'text'
    },
    {
        label: 'Status',
        fieldName: 'status',
        type: 'text'
    },
    {
        label: 'Date',
        fieldName: 'recordDate',
        type: 'date-local',
        sortable: true /*,
        typeAttributes: {
            year: 'numeric',
            month: '2-digit',
            day: '2-digit'
        } */
    }
];

export default class RelatedRecordsTable extends LightningElement {
    @api recordId;

    @track records = [];

    columns = COLUMNS;

    selectedStatus = 'All';
    sortBy = 'Name';
    sortDirection = 'ASC';

    isLoading = false;
    errorMessage;

    hasNextPage = false;
    nextCursor;

    // Guarda o cursor utilizado para abrir cada página.
    cursorHistory = [null];
    currentPageIndex = 0;

    // Ajusta estes valores aos valores reais da picklist Status__c.
    statusOptions = [
        { label: 'All', value: 'All' },
        { label: 'New', value: 'New' },
        { label: 'In Progress', value: 'In Progress' },
        { label: 'Completed', value: 'Completed' },
        { label: 'On Hold', value: 'On Hold' },
        { label: 'Cancelled', value: 'Cancelled' }
    ];

    connectedCallback() {
        this.loadRecords(null);
    }

    get sortByField() {
        return this.sortBy === 'Name' ? 'recordName' : 'recordDate';
    }

    get datatableSortDirection() {
        return this.sortDirection.toLowerCase();
    }
    get recordCount() {
        return this.records.length;
    }

    get isPreviousDisabled() {
        return this.currentPageIndex === 0 || this.isLoading;
    }

    get isNextDisabled() {
        return !this.hasNextPage || this.isLoading;
    }

    async loadRecords(cursor) {
        if (!this.recordId) {
            this.errorMessage = 'Unable to identify the record Object A.';
            return;
        }

        this.isLoading = true;
        this.errorMessage = undefined;

        try {
            const result = await getRelatedRecords({
                projectId: this.recordId,
                statusFilter: this.selectedStatus,
                sortBy: this.sortBy,
                sortDirection: this.sortDirection,
                cursor: cursor,
                pageSize: PAGE_SIZE
            });

            this.records = result.records || [];
            this.hasNextPage = result.hasNextPage;
            this.nextCursor = result.nextCursor;
        } catch (error) {
            this.records = [];
            this.hasNextPage = false;
                this.nextCursor = undefined;

            this.errorMessage =
                error?.body?.message ||
                error?.message ||
                'An error occurred while loading the records.';
        } finally {
            this.isLoading = false;
        }
    }

    handleStatusChange(event) {
        this.selectedStatus = event.detail.value;
        this.resetPagination();
    }

    handleSort(event) {
        const fieldName = event.detail.fieldName;
        const requestedDirection = event.detail.sortDirection;
        if (fieldName === 'recordName') {
            this.sortBy = 'Name';
        } else if (fieldName === 'recordDate') {
            this.sortBy = 'Date__c';
        } else {
            return;
        }
        console.log('Campo para Apex:', this.sortBy);
        console.log('Direção para Apex:', this.sortDirection);
        this.sortDirection =  requestedDirection === 'asc' ? 'ASC' : 'DESC';

        this.resetPagination();
    }

    handleNext() {
        if (!this.hasNextPage || !this.nextCursor || this.isLoading) {
            return;
        }
        this.cursorHistory = [
            ...this.cursorHistory.slice(0, this.currentPageIndex + 1),
            this.nextCursor
        ];
        this.currentPageIndex += 1;
        this.loadRecords(this.cursorHistory[this.currentPageIndex]);
    }

    handlePrevious() {
        if (this.currentPageIndex === 0 || this.isLoading) {
            return;
        }
        this.currentPageIndex -= 1;
        this.loadRecords(this.cursorHistory[this.currentPageIndex]);
    }

    resetPagination() {
        this.cursorHistory = [null];
        this.currentPageIndex = 0;
        this.hasNextPage = false;
        this.nextCursor = undefined;
        this.loadRecords(null);
    }
}