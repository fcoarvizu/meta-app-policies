USE [ventas]
GO
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
/*	Autor		: Arvi
    Fecha		: 2026-07-23
    Descripcion	: Proyecto MES. Este SP es un wrapper que llama al ApiCall Generico de costos en este server puente.
                    Dependiendo del API name que se ejecuta, procesa el JSON respectivo que regresa el ApiCall generico
                    y lo devuelve en forma de DataSet. Se utiliza este server 'puente' ya que el de costos no soporta 
                    llamado API via OaMethd debido a la version 2012 de SQL Server que tiene instalado.
	Modificacion: 
*/
ALTER PROC CtsSch.CallAPI_Bridge
    @psURL NVARCHAR(4000) = ''  
    , @psPostData NVARCHAR(MAX) = ''
    , @psIdRequest NVARCHAR(MAX) = ''
    , @pnClaUsuarioMod INT
    , @psBearerToken VARCHAR(8000) = NULL
    , @psApigeeApiKey VARCHAR(8000) = NULL
    , @psMethod VARCHAR(10) = 'POST'
    , @psContentType VARCHAR(60) = 'application/json'
    , @psApiName VARCHAR(300) = NULL
    , @pnEsDebug INT = 0
AS  
BEGIN  
    SET NOCOUNT ON;
    DECLARE @sResp NVARCHAR(MAX)
        , @nStatus INT

    EXEC CTSSch.CallAPI
        @psURL              = @psURL
        , @psPostData       = @psPostData
        , @psIdRequest      = @psIdRequest
        , @pnClaUsuarioMod  = @pnClaUsuarioMod
        , @psBearerToken    = @psBearerToken
        , @psApigeeApiKey   = @psApigeeApiKey
        , @psMethod         = @psMethod
        , @psContentType    = @psContentType
        , @pnEsDebug        = @pnEsDebug

    SELECT @sResp = ResponseBody FROM CTSSch.CtsAPICallLog WITH (NOLOCK) WHERE Id = @psIdRequest  
  
    -- * Valida respuesta antes de parsear  
    SET @nStatus = TRY_CONVERT(INT, JSON_VALUE(@sResp, '$.status_code'));  
  
    IF @nStatus <> 200 OR @nStatus IS NULL OR ISJSON(@sResp) = 0  
    BEGIN  
        SELECT @psIdRequest                          AS IdRequest,  
               @nStatus                              AS StatusCode,  
               JSON_VALUE(@sResp, '$.message')       AS Mensaje,  
               @sResp                                AS ResponseBody;  -- * Crudo para diagnóstico  
        RETURN;  
    END  

    IF @psApiName = 'GetCostoConsumoMpAceria_Inv'
    BEGIN
        SELECT * FROM  OPENJSON(@sResp, '$.data')
        WITH (
            claUbicacion        INT             '$.claUbicacion'
            , claColada         INT             '$.claColada'
            , claHorno          INT             '$.claHorno'
            --, claHorno        VARCHAR(60)     '$.claHorno'
            , claSecuencia      INT             '$.claSecuencia'
            , claTurno          INT             '$.claTurno'
            , claMolino         INT             '$.claMolino'
            , esColadaValida    INT             '$.esColadaValida'
        )
    END
    ELSE IF @psApiName = 'GetCostoConsumoMpAceria_Prod'
    BEGIN
        SELECT * FROM  OPENJSON(@sResp, '$.data')
        WITH (
            claUbicacion            INT             '$.claUbicacion'
            , periodo               INT             '$.periodo'
            , claArticulo           INT             '$.claArticulo'
            , descArticulo          VARCHAR(300)    '$.descArticulo'
            , claArticuloMP         INT             '$.claArticuloMP'
            , descArticuloMP        VARCHAR(300)    '$.descArticuloMP'
            , claHorno              INT             '$.claHorno'
            , nomHorno              VARCHAR(300)    '$.nomHorno'
            , claMolino             INT             '$.claMolino'
            , descMolino            VARCHAR(300)    '$.descMolino'
            , claTurno              INT             '$.claTurno'
            , descTurno             VARCHAR(300)    '$.descTurno'
            , claColada             INT             '$.claColada'
            , claSecuencia          INT             '$.claSecuencia'
            , tonProdArticulo       NUMERIC(22,6)   '$.tonProdArticulo'
            , tonCargaArticuloMP    NUMERIC(22,6)   '$.tonCargaArticuloMP'
            , claTipoInventario     INT             '$.claTipoInventario'
            , claTipoInventarioMP   INT             '$.claTipoInventarioMP'
            , esColadaValida        INT             '$.esColadaValida'
        )
    END
    ELSE IF @psApiName = 'GetMovProduccionCorte'
    BEGIN
        SELECT * FROM  OPENJSON(@sResp, '$.data')
        WITH (
            claUbicacion        INT             '$.claUbicacion'
            , claAnioMes        INT             '$.claAnioMes'
            , claArticulo       INT             '$.claArticulo'
            , claArticuloMovInt INT             '$.claArticuloMovInt'
            , kilos             INT             '$.kilos'
        )
    END
    ELSE IF @psApiName = 'GetCtsIVecOperacion'
    BEGIN
        SELECT * FROM  OPENJSON(@sResp, '$.data')
        WITH (
            claUbicacion        INT             '$.claUbicacion'
            , periodo           INT             '$.periodo'
            , idProducto        INT             '$.idProducto'
            , claGrupoCosteo    INT             '$.claGrupoCosteo'
            , kilos             NUMERIC(22,6)   '$.kilos'
            , folioCrc          INT             '$.folioCrc'
        )
    END
       
END
GO
